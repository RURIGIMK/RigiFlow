import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../ingestion/models/transaction_model.dart';

class FirestoreSyncService {
  static final FirestoreSyncService _instance = FirestoreSyncService._internal();
  factory FirestoreSyncService() => _instance;
  FirestoreSyncService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Pushes one transaction to this user's private Firestore collection.
  /// Deliberately excludes raw_sms — a parent device only ever needs the
  /// structured fields to display a transaction; the raw message text
  /// never needs to leave the host device, even into the user's own
  /// private cloud storage.
  Future<void> syncTransaction(TransactionModel tx) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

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
    } catch (_) {
      // Best-effort: a failed sync must never block or crash local SMS
      // ingestion. The host device's local DB remains the source of
      // truth regardless of connectivity.
    }
  }

  Future<void> syncTransactionsBatch(List<TransactionModel> transactions) async {
    if (transactions.isEmpty) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    try {
      final collection = _firestore.collection('users').doc(uid).collection('transactions');
      // Firestore batches cap at 500 writes — chunk to stay safely under.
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
    } catch (_) {
      // Best-effort, same as above.
    }
  }

  /// Bank transactions without a unique M-Pesa-style code get a stable
  /// synthetic ID from their own content, so re-syncing the same
  /// transaction never creates a duplicate document in Firestore.
  String _fallbackId(TransactionModel tx) {
    return '${tx.source.name}_${tx.timestamp.millisecondsSinceEpoch}_${tx.amount.toStringAsFixed(2)}';
  }
}