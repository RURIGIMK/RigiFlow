import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../auth/auth_gate.dart';
import '../auth/auth_service.dart';
import '../ingestion/models/transaction_model.dart';
import '../shell/app_lock.dart';
import '../shell/app_shell.dart';
import '../statements/import_screen.dart';
import 'ai_check_sheet.dart';
import '../sync/firestore_sync_service.dart';
import '../transactions/database/transaction_db.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final user = ref.watch(authStateProvider).valueOrNull;
    final mirrorError = ref.watch(mirrorErrorProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.only(bottom: Space.xxxl * 2), children: [
        if (user != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
            child: RFCard(
              child: Row(children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: c.tint(c.brand, 0.2),
                  child: Text(
                    (user.displayName ?? user.email ?? '?').trim().characters.first.toUpperCase(),
                    style: context.text.titleMedium?.copyWith(color: c.brand),
                  ),
                ),
                const Gap(Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(user.displayName ?? 'Signed in', style: context.text.titleSmall),
                    if (user.email != null) Text(user.email!, style: context.text.bodySmall),
                  ]),
                ),
                StatusPill(s.isHost ? 'Main phone' : 'Viewer', color: s.isHost ? c.brand : c.info),
              ]),
            ),
          ),

        const SectionHeader('Appearance'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
              ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto_rounded)),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => notifier.setThemeMode(v.first),
          ),
        ),

        const SectionHeader('Privacy'),
        RFGroup(children: [
          SwitchListTile(
            secondary: IconBadge(Icons.visibility_off_rounded, color: c.textSecondary, size: 36),
            title: const Text('Hide amounts'),
            subtitle: const Text('Show •••• instead of balances. The eye on Home toggles it too.'),
            value: s.hideAmounts,
            onChanged: (_) => notifier.toggleHideAmounts(),
          ),
          SwitchListTile(
            secondary: IconBadge(Icons.fingerprint_rounded, color: c.textSecondary, size: 36),
            title: const Text('App lock'),
            subtitle: const Text('Fingerprint, face or PIN when opening RigiFlow'),
            value: s.appLock,
            onChanged: (v) async {
              if (v) {
                final svc = AppLockService();
                if (!await svc.isAvailable()) {
                  if (context.mounted) showToast(context, 'Set a screen lock on this phone first', icon: Icons.lock_outline_rounded);
                  return;
                }
                if (!await svc.authenticate()) return;
              }
              notifier.setAppLock(v);
            },
          ),
        ]),

        const SectionHeader('Data'),
        RFGroup(children: [
          RFListRow(
            icon: Icons.upload_file_rounded,
            iconColor: c.info,
            title: 'Import statements',
            subtitle: 'M-PESA PDF, bank CSV, or rescan SMS',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
          ),
          RFListRow(
            icon: Icons.download_rounded,
            iconColor: c.income,
            title: 'Export to CSV',
            subtitle: 'Every transaction, for Excel or Sheets',
            onTap: () => _export(context),
          ),
          RFListRow(
            icon: Icons.auto_awesome_rounded,
            iconColor: c.brand,
            title: 'Check AI connection',
            subtitle: 'Find out why Insights or Ask can\'t reach Gemini',
            onTap: () => showAiCheck(context),
          ),
          if (s.isHost)
            RFListRow(
              icon: Icons.cloud_upload_rounded,
              iconColor: c.savings,
              title: 'Sync now',
              subtitle: 'Re-upload everything so your other devices match',
              onTap: () => _syncNow(context),
            ),
        ]),

        const SectionHeader('Household'),
        if (s.isHost) const _HostHousehold() else _ViewerHousehold(ownerUid: s.householdOwnerUid, error: mirrorError),

        const SectionHeader('Account'),
        RFGroup(children: [
          RFListRow(
            icon: Icons.phonelink_setup_rounded,
            title: 'Change device role',
            subtitle: s.isHost ? 'This phone reads SMS' : 'This device views synced data',
            onTap: () => _changeRole(context, ref),
          ),
          RFListRow(
            icon: Icons.logout_rounded,
            title: 'Sign out',
            onTap: () => _signOut(context, ref),
          ),
        ]),

        const SectionHeader('Danger zone'),
        RFGroup(children: [
          RFListRow(
            icon: Icons.phonelink_erase_rounded,
            iconColor: c.danger,
            title: 'Delete data on this phone',
            subtitle: 'Transactions, payees, budgets, goals and loans',
            onTap: () => _deleteLocal(context, ref),
          ),
          if (s.isHost)
            RFListRow(
              icon: Icons.cloud_off_rounded,
              iconColor: c.danger,
              title: 'Delete cloud copy',
              subtitle: 'Removes synced data and household access',
              onTap: () => _deleteCloud(context),
            ),
        ]),

        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.xxl, Space.page, 0),
          child: Text(
            'RigiFlow reads financial SMS on your main phone and keeps everything in a local database. '
            'A copy of your transactions syncs to your private Firebase space so your other devices and anyone '
            'you add to your household can view it. AI features send category totals only, never raw messages. '
            'RigiFlow never moves money: payments open M-PESA, where you confirm with your PIN.',
            style: context.text.bodySmall?.copyWith(color: c.textTertiary),
          ),
        ),
      ]),
    );
  }

  static Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _export(BuildContext context) async {
    final txs = await TransactionDatabase().getAll();
    if (txs.isEmpty) {
      if (context.mounted) showToast(context, 'Nothing to export yet', icon: Icons.info_outline_rounded);
      return;
    }
    final bytes = Uint8List.fromList(utf8.encode(transactionsToCsv(txs)));
    final now = DateTime.now();
    final name = 'rigiflow-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.csv';
    try {
      final path = await FilePicker.platform.saveFile(fileName: name, bytes: bytes, type: FileType.custom, allowedExtensions: ['csv']);
      if (path != null && context.mounted) showToast(context, 'Exported ${txs.length} transactions');
    } catch (e) {
      if (context.mounted) showToast(context, 'Export failed: $e', icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _syncNow(BuildContext context) async {
    showToast(context, 'Syncing…', icon: Icons.cloud_sync_rounded);
    try {
      final n = await FirestoreSyncService().syncEverything();
      if (context.mounted) showToast(context, 'Synced $n transactions');
    } catch (e) {
      if (context.mounted) showToast(context, 'Sync failed: $e', icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _changeRole(BuildContext context, WidgetRef ref) async {
    final ok = await _confirm(context, 'Change device role?',
        'You\'ll go back to the setup screen to choose whether this phone reads SMS or views synced data. Your data stays.', 'Continue');
    if (!ok) return;
    await resetOnboarding(ref.read(sharedPreferencesProvider));
    ref.invalidate(settingsProvider);
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await _confirm(context, 'Sign out?', 'Data on this phone stays until you delete it.', 'Sign out');
    if (!ok) return;
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    await AuthService().signOut();
  }

  Future<void> _deleteLocal(BuildContext context, WidgetRef ref) async {
    final ok = await _confirm(context, 'Delete data on this phone?',
        'This can\'t be undone. If this is your main phone, you can rebuild history by rescanning your SMS inbox.', 'Delete');
    if (!ok) return;
    await AppDatabase().clearAll();
    ref.bumpData();
    if (context.mounted) showToast(context, 'Local data deleted');
  }

  Future<void> _deleteCloud(BuildContext context) async {
    final ok = await _confirm(context, 'Delete cloud copy?',
        'Synced transactions, balances and household access will be removed. Data on this phone stays.', 'Delete');
    if (!ok) return;
    try {
      await FirestoreSyncService().deleteCloudData();
      if (context.mounted) showToast(context, 'Cloud copy deleted');
    } catch (e) {
      if (context.mounted) showToast(context, 'Couldn\'t delete: $e', icon: Icons.error_outline_rounded);
    }
  }
}

/// RFC 4180 CSV of transactions, newest first.
String transactionsToCsv(List<TransactionModel> txs) {
  String cell(Object? v) {
    final s = v?.toString() ?? '';
    return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final b = StringBuffer('date,time,direction,amount,fee,category,counterparty,source,code,reference,balance_after\r\n');
  for (final t in txs) {
    final d = t.timestamp;
    b.write([
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}',
      t.isIncome ? 'in' : 'out',
      t.amount.toStringAsFixed(2),
      t.fee?.toStringAsFixed(2),
      t.category,
      t.counterparty,
      t.source.label,
      t.transactionCode,
      t.reference,
      t.balanceAfter?.toStringAsFixed(2),
    ].map(cell).join(','));
    b.write('\r\n');
  }
  return b.toString();
}

/// Main phone: who may view your data. A viewer shares their code (their
/// account id) from their own Settings; you paste it here.
class _HostHousehold extends StatefulWidget {
  const _HostHousehold();

  @override
  State<_HostHousehold> createState() => _HostHouseholdState();
}

class _HostHouseholdState extends State<_HostHousehold> {
  late Future<List<HouseholdViewer>> _viewers = FirestoreSyncService().listViewers();

  void _reload() => setState(() => _viewers = FirestoreSyncService().listViewers());

  Future<void> _add() async {
    final code = TextEditingController();
    final label = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a viewer'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('On their device, open Settings → Household and copy "Your code". They\'ll see your transactions and balances, read only.',
              style: ctx.text.bodySmall),
          const Gap(Space.md),
          TextField(controller: label, decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Mum')),
          const Gap(Space.sm),
          TextField(controller: code, decoration: const InputDecoration(labelText: 'Their code')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || code.text.trim().isEmpty) return;
    try {
      await FirestoreSyncService().addViewer(code.text.trim(), label.text.trim().isEmpty ? 'Viewer' : label.text.trim());
      _reload();
      if (mounted) showToast(context, 'Viewer added');
    } catch (e) {
      if (mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return FutureBuilder<List<HouseholdViewer>>(
      future: _viewers,
      builder: (context, snap) {
        final list = snap.data ?? const <HouseholdViewer>[];
        return RFGroup(children: [
          for (final v in list)
            RFListRow(
              icon: Icons.person_rounded,
              iconColor: c.info,
              title: v.label,
              subtitle: 'Can view since ${Fmt.shortDate(v.addedAt)}',
              trailing: IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close_rounded),
                onPressed: () async {
                  await FirestoreSyncService().removeViewer(v.uid);
                  _reload();
                },
              ),
            ),
          RFListRow(
            icon: Icons.person_add_alt_1_rounded,
            iconColor: c.brand,
            title: 'Add a viewer',
            subtitle: snap.hasError ? 'Couldn\'t load viewers. Check your connection.' : 'A partner or parent sees your data, read only',
            onTap: _add,
          ),
        ]);
      },
    );
  }
}

/// Viewer device: share your code, and choose whose data to view.
class _ViewerHousehold extends ConsumerWidget {
  final String? ownerUid;
  final String? error;
  const _ViewerHousehold({required this.ownerUid, required this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final myUid = FirestoreSyncService().myUid;
    return RFGroup(children: [
      RFListRow(
        icon: Icons.qr_code_rounded,
        iconColor: c.brand,
        title: 'Your code',
        subtitle: myUid ?? 'Sign in first',
        trailing: myUid == null
            ? null
            : IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: myUid));
                  showToast(context, 'Code copied. Send it to the account owner.');
                },
              ),
      ),
      RFListRow(
        icon: Icons.people_alt_rounded,
        iconColor: c.info,
        title: ownerUid == null ? 'Viewing your own account' : 'Viewing a household member',
        subtitle: error != null ? 'Not connected: ask them to add your code' : (ownerUid ?? 'Your other phone syncs here'),
        onTap: () => _choose(context, ref),
      ),
    ]);
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController(text: ownerUid ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Whose data?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Paste the code of the person whose main phone you want to view. Leave empty for your own account.',
              style: ctx.text.bodySmall),
          const Gap(Space.md),
          TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Owner code')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (result == null) return;
    final notifier = ref.read(settingsProvider.notifier);
    if (result.isEmpty) {
      await notifier.setHouseholdOwner(null);
    } else {
      if (!await FirestoreSyncService().canView(result)) {
        if (context.mounted) showToast(context, 'No access yet. Ask them to add your code first.', icon: Icons.lock_outline_rounded);
        return;
      }
      await notifier.setHouseholdOwner(result);
    }
    // Switching owners: start from a clean local copy.
    await AppDatabase().clearAll();
    ref.bumpData();
  }
}
