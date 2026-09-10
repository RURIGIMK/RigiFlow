import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../ingestion/models/transaction_model.dart';

class FirestoreSyncService {
  static final FirestoreSyncService _instance = FirestoreSyncService._internal();
  factory FirestoreSyncService() => _instance;
  FirestoreSyncService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> syncTransaction(TransactionModel tx) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      // ignore: avoid_print
      print('[FirestoreSync] Skipped — no signed-in user.');
      return;
    }

    final docId = tx.transactionCode ?? _fallbackId(tx);
    final data = tx.toMap()
      ..remove('id')
      ..remove('raw_sms');

    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('transactions')
          .doc(docId)
          .set(data, SetOptions(merge: true));
      // ignore: avoid_print
      print('[FirestoreSync] Wrote users/$uid/transactions/$docId');
    } catch (e) {
      // ignore: avoid_print
      print('[FirestoreSync] FAILED for users/$uid/transactions/$docId — $e');
    }
  }

  Future<void> syncTransactionsBatch(List<TransactionModel> transactions) async {
    if (transactions.isEmpty) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      // ignore: avoid_print
      print('[FirestoreSync] Batch skipped — no signed-in user.');
      return;
    }

    try {
      final collection = _firestore.collection('users').doc(uid).collection('transactions');
      for (var i = 0; i < transactions.length; i += 400) {
        final end = (i + 400 > transactions.length) ? transactions.length : i + 400;
        final chunk = transactions.sublist(i, end);
        final batch = _firestore.batch();
        for (final tx in chunk) {
          final docId = tx.transactionCode ?? _fallbackId(tx);
          final data = tx.toMap()..remove('id')..remove('raw_sms');
          batch.set(collection.doc(docId), data, SetOptions(merge: true));
        }
        await batch.commit();
      }
      // ignore: avoid_print
      print('[FirestoreSync] Batch wrote ${transactions.length} transactions for $uid');
    } catch (e) {
      // ignore: avoid_print
      print('[FirestoreSync] Batch FAILED for $uid — $e');
    }
  }

  String _fallbackId(TransactionModel tx) {
    return '${tx.source.name}_${tx.timestamp.millisecondsSinceEpoch}_${tx.amount.toStringAsFixed(2)}';
  }
}