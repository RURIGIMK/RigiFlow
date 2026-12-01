import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../activity/activity_screen.dart';
import '../home/home_screen.dart';
import '../ingestion/ingestion_pipeline.dart';
import '../ingestion/sms_listener_service.dart';
import '../insights/insights_screen.dart';
import '../pay/pay_screen.dart';
import '../sync/firestore_sync_service.dart';
import '../wealth/wealth_screen.dart';

enum ShellTab { home, activity, pay, wealth, insights }

final shellTabProvider = StateProvider<ShellTab>((ref) => ShellTab.home);

/// Viewer devices: cloud mirror status, shown on Home and in Settings.
final mirrorErrorProvider = StateProvider<String?>((ref) => null);

/// The signed-in app: five tabs, plus the plumbing that keeps data fresh
/// (live SMS on host phones, the cloud mirror on viewer devices, and a
/// refresh whenever the app returns to the foreground).
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  StreamSubscription<IngestOutcome>? _events;
  StreamSubscription<void>? _mirror;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _events = IngestionPipeline.events.listen((_) => ref.bumpData());
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final settings = ref.read(settingsProvider);
    if (settings.isHost) {
      IngestionPipeline.cloudSink = FirestoreSyncService().syncTransactionsBatch;
      final sms = SmsListenerService();
      final state = await sms.checkPermissionStatus().timeout(
            const Duration(seconds: 5),
            onTimeout: () => SmsPermissionState.denied,
          );
      if (state == SmsPermissionState.granted) sms.startListening();
    } else if (settings.isViewer) {
      _startMirror(settings.householdOwnerUid);
    }
  }

  void _startMirror(String? ownerUid) {
    _mirror?.cancel();
    final owner = ownerUid ?? FirestoreSyncService().myUid;
    if (owner == null) return;
    _mirror = FirestoreSyncService().mirror(owner, onError: (e) {
      if (mounted) ref.read(mirrorErrorProvider.notifier).state = '$e';
    });
    // The mirror writes to SQLite; refresh screens shortly after changes.
    _mirror!.onData((_) {
      if (mounted) {
        ref.read(mirrorErrorProvider.notifier).state = null;
        ref.bumpData();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The background SMS isolate may have saved transactions meanwhile.
    if (state == AppLifecycleState.resumed) ref.bumpData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _events?.cancel();
    _mirror?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.householdOwnerUid), (prev, next) {
      if (ref.read(settingsProvider).isViewer) _startMirror(next);
    });
    final tab = ref.watch(shellTabProvider);
    final c = context.rf;

    const pages = [HomeScreen(), ActivityScreen(), PayScreen(), WealthScreen(), InsightsScreen()];

    return Scaffold(
      body: IndexedStack(index: tab.index, children: pages),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
        child: NavigationBar(
          selectedIndex: tab.index,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            ref.read(shellTabProvider.notifier).state = ShellTab.values[i];
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'Activity'),
            NavigationDestination(
                icon: Icon(Icons.send_to_mobile_outlined), selectedIcon: Icon(Icons.send_to_mobile_rounded), label: 'Pay'),
            NavigationDestination(
                icon: Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: Icon(Icons.account_balance_wallet_rounded),
                label: 'Wealth'),
            NavigationDestination(
                icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights_rounded), label: 'Insights'),
          ],
        ),
      ),
    );
  }
}
