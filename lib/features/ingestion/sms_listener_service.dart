import 'dart:async';

import 'package:another_telephony/telephony.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:shared_preferences/shared_preferences.dart';

import '../../firebase_options.dart';
import '../sync/firestore_sync_service.dart';
import 'ingestion_pipeline.dart';
import 'models/transaction_model.dart';
import 'parsing/parse_result.dart';
import 'parsing/parser_patterns.dart';
import 'parsing/sms_parser.dart';

/// Runs in a fresh background isolate when an SMS arrives while the app
/// is closed. Firebase must be initialised again here before the cloud
/// sink can write; if that fails the transaction is still saved locally
/// and goes up on the next "Sync now" or batch sync.
@pragma('vm:entry-point')
Future<void> backgroundMessageHandler(SmsMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
    if (await SmsListenerService.isHostDevice()) {
      IngestionPipeline.cloudSink = FirestoreSyncService().syncTransactionsBatch;
    }
  } catch (_) {}

  await IngestionPipeline().ingestSms(
    sender: message.address ?? '',
    body: message.body ?? '',
    receivedAt: DateTime.fromMillisecondsSinceEpoch(message.date ?? DateTime.now().millisecondsSinceEpoch),
  );
}

class ImportProgress {
  final int scanned;
  final int total;
  final int matched;
  const ImportProgress({required this.scanned, required this.total, required this.matched});
  double get fraction => total == 0 ? 0 : scanned / total;
}

enum SmsPermissionState { granted, denied, permanentlyDenied }

/// Reads M-PESA, bank and CDSC SMS on the host phone. Parsing and
/// everything after it lives in [IngestionPipeline].
class SmsListenerService {
  static final SmsListenerService _instance = SmsListenerService._internal();
  factory SmsListenerService() => _instance;
  SmsListenerService._internal();

  final Telephony _telephony = Telephony.instance;
  bool _isListening = false;
  bool _isImporting = false;

  static const int _maxMessagesToScan = 20000;
  static const Duration _importTimeBudget = Duration(seconds: 90);

  /// Transactions saved while the app is open.
  Stream<TransactionModel> get newTransactions => IngestionPipeline.events
      .where((e) => e.transaction != null && e.isNew)
      .map((e) => e.transaction!);

  static Future<bool> isHostDevice() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('device_role') == 'host';
  }

  Future<SmsPermissionState> requestPermissions() async => _mapStatus(await ph.Permission.sms.request());

  Future<SmsPermissionState> checkPermissionStatus() async {
    try {
      return _mapStatus(await ph.Permission.sms.status);
    } catch (_) {
      // No permission plugin on this platform (iOS, desktop, tests).
      return SmsPermissionState.denied;
    }
  }

  SmsPermissionState _mapStatus(ph.PermissionStatus status) {
    if (status.isGranted) return SmsPermissionState.granted;
    if (status.isPermanentlyDenied) return SmsPermissionState.permanentlyDenied;
    return SmsPermissionState.denied;
  }

  Future<bool> requestBatteryOptimizationExemption() async {
    final status = await ph.Permission.ignoreBatteryOptimizations.status;
    if (status.isGranted) return true;
    return (await ph.Permission.ignoreBatteryOptimizations.request()).isGranted;
  }

  void startListening() {
    if (_isListening) return;
    _isListening = true;
    _telephony.listenIncomingSms(
      onNewMessage: (SmsMessage message) {
        IngestionPipeline().ingestSms(
          sender: message.address ?? '',
          body: message.body ?? '',
          receivedAt: DateTime.fromMillisecondsSinceEpoch(message.date ?? DateTime.now().millisecondsSinceEpoch),
        );
      },
      onBackgroundMessage: backgroundMessageHandler,
    );
  }

  /// Scans the existing inbox once (newest first, capped by count and
  /// time) and saves anything financial. Returns how many were new.
  Future<int> importExistingInbox({void Function(ImportProgress progress)? onProgress}) async {
    if (_isImporting) return 0;
    _isImporting = true;
    try {
      final messages = await _telephony.getInboxSms(
        columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
        sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
      );

      final total = messages.length;
      var scanned = 0;
      var matched = 0;
      final stopwatch = Stopwatch()..start();
      final results = <ParseResult>[];

      for (final message in messages) {
        scanned++;
        if (scanned > _maxMessagesToScan || stopwatch.elapsed > _importTimeBudget) break;
        final sender = message.address ?? '';
        if (ParserPatterns.isKnownSender(sender)) {
          final r = SmsParser.parseAll(
            sender: sender,
            body: message.body ?? '',
            receivedAt: DateTime.fromMillisecondsSinceEpoch(message.date ?? 0),
          );
          if (!r.isEmpty) {
            results.add(r);
            if (r.transaction != null) matched++;
          }
        }
        if (scanned % 50 == 0) {
          onProgress?.call(ImportProgress(scanned: scanned, total: total, matched: matched));
          await Future<void>.delayed(Duration.zero);
        }
      }
      onProgress?.call(ImportProgress(scanned: scanned, total: total, matched: matched));
      return IngestionPipeline().ingestBatch(results);
    } finally {
      _isImporting = false;
    }
  }
}
