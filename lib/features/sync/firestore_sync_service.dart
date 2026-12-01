import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../accounts/accounts_repository.dart';
import '../ingestion/models/transaction_model.dart';
import '../transactions/database/transaction_db.dart';

/// Someone allowed to view this account's synced data.
class HouseholdViewer {
  final String uid;
  final String label;
  final DateTime addedAt;
  const HouseholdViewer({required this.uid, required this.label, required this.addedAt});
}

/// Cloud copy of transactions and account balances.
///
/// Host phones write `users/{uid}/transactions` and `users/{uid}/accounts`.
/// Viewer devices (your second device, or a household member you've
/// added) mirror those collections into their local database, so every
/// screen works offline and unchanged. Access is enforced by
/// `firestore.rules`: owners read and write; viewers listed under
/// `users/{owner}/viewers/{viewerUid}` read only.
class FirestoreSyncService {
  static final FirestoreSyncService _instance = FirestoreSyncService._internal();
  factory FirestoreSyncService() => _instance;
  FirestoreSyncService._internal();

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  CollectionReference<Map<String, dynamic>> _tx(String uid) =>
      _firestore.collection('users').doc(uid).collection('transactions');
  CollectionReference<Map<String, dynamic>> _accounts(String uid) =>
      _firestore.collection('users').doc(uid).collection('accounts');
  CollectionReference<Map<String, dynamic>> _viewers(String uid) =>
      _firestore.collection('users').doc(uid).collection('viewers');

  void _log(String msg) {
    if (kDebugMode) debugPrint('[FirestoreSync] $msg');
  }

  // ---------------- host: write ----------------

  Future<void> syncTransaction(TransactionModel tx) => syncTransactionsBatch([tx]);

  Future<void> syncTransactionsBatch(List<TransactionModel> transactions) async {
    if (transactions.isEmpty) return;
    final uid = _uid;
    if (uid == null) {
      _log('skipped, no signed-in user');
      return;
    }
    try {
      final col = _tx(uid);
      for (var i = 0; i < transactions.length; i += 400) {
        final chunk = transactions.sublist(i, i + 400 > transactions.length ? transactions.length : i + 400);
        final batch = _firestore.batch();
        for (final tx in chunk) {
          batch.set(col.doc(tx.syncId), tx.toCloudMap(), SetOptions(merge: true));
        }
        await batch.commit();
      }
      await syncAccounts();
      _log('wrote ${transactions.length} transactions');
    } catch (e) {
      _log('batch failed: $e');
    }
  }

  Future<void> syncAccounts() async {
    final uid = _uid;
    if (uid == null) return;
    final accounts = await AccountsRepository().getAll();
    if (accounts.isEmpty) return;
    final batch = _firestore.batch();
    for (final a in accounts) {
      batch.set(_accounts(uid).doc(a.key), a.toMap(), SetOptions(merge: true));
    }
    await batch.commit();
  }

  /// Uploads everything on this device. Returns how many transactions.
  Future<int> syncEverything() async {
    final all = await TransactionDatabase().getAll();
    await syncTransactionsBatch(all);
    return all.length;
  }

  /// Pushes a category change made on the host.
  Future<void> updateCategory(TransactionModel tx, String category) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _tx(uid).doc(tx.syncId).set({'category': category}, SetOptions(merge: true));
    } catch (e) {
      _log('category update failed: $e');
    }
  }

  // ---------------- viewer: mirror ----------------

  /// Keeps this device's database in step with [ownerUid]'s cloud data.
  /// Cancel the returned subscription to stop.
  StreamSubscription<void> mirror(String ownerUid, {void Function(Object error)? onError}) {
    final controller = StreamController<void>();
    final txSub = _tx(ownerUid).snapshots().listen((snap) async {
      final upserts = <TransactionModel>[];
      final deletes = <String>[];
      for (final change in snap.docChanges) {
        if (change.type == DocumentChangeType.removed) {
          deletes.add(change.doc.id);
          continue;
        }
        final data = change.doc.data();
        if (data == null) continue;
        upserts.add(TransactionModel.fromMap({...data, 'sync_id': change.doc.id, 'origin': TransactionOrigin.sync.name}));
      }
      await TransactionDatabase().upsertBySyncId(upserts);
      await TransactionDatabase().deleteBySyncIds(deletes);
      if (!controller.isClosed) controller.add(null);
    }, onError: (Object e) => onError?.call(e));

    final accSub = _accounts(ownerUid).snapshots().listen((snap) async {
      final repo = AccountsRepository();
      for (final change in snap.docChanges) {
        final data = change.doc.data();
        if (change.type == DocumentChangeType.removed) {
          await repo.delete(change.doc.id);
        } else if (data != null) {
          await repo.upsert(Account.fromMap({...data, 'key': change.doc.id}));
        }
      }
      if (!controller.isClosed) controller.add(null);
    }, onError: (Object e) => onError?.call(e));

    controller.onCancel = () async {
      await txSub.cancel();
      await accSub.cancel();
    };
    return controller.stream.listen((_) {});
  }

  // ---------------- household ----------------

  String? get myUid => _uid;

  Future<List<HouseholdViewer>> listViewers() async {
    final uid = _uid;
    if (uid == null) return [];
    final snap = await _viewers(uid).get();
    return snap.docs
        .map((d) => HouseholdViewer(
              uid: d.id,
              label: d.data()['label'] as String? ?? 'Viewer',
              addedAt: (d.data()['addedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
            ))
        .toList();
  }

  Future<void> addViewer(String viewerUid, String label) async {
    final uid = _uid;
    if (uid == null) throw StateError('Sign in first.');
    if (viewerUid.trim() == uid) throw ArgumentError('That is your own code.');
    await _viewers(uid).doc(viewerUid.trim()).set({'label': label, 'addedAt': FieldValue.serverTimestamp()});
  }

  Future<void> removeViewer(String viewerUid) async {
    final uid = _uid;
    if (uid == null) return;
    await _viewers(uid).doc(viewerUid).delete();
  }

  /// True when the signed-in user may read [ownerUid]'s data.
  Future<bool> canView(String ownerUid) async {
    final uid = _uid;
    if (uid == null) return false;
    if (uid == ownerUid) return true;
    try {
      final doc = await _viewers(ownerUid).doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  /// Deletes this user's cloud transactions, accounts and viewer grants.
  Future<void> deleteCloudData() async {
    final uid = _uid;
    if (uid == null) return;
    for (final col in [_tx(uid), _accounts(uid), _viewers(uid)]) {
      while (true) {
        final snap = await col.limit(400).get();
        if (snap.docs.isEmpty) break;
        final batch = _firestore.batch();
        for (final d in snap.docs) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
    }
  }
}
