import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../ingestion/models/transaction_model.dart';
import '../ingestion/sms_listener_service.dart';
import '../transactions/database/transaction_db.dart';
import '../transactions/models/category.dart';
import 'add_transaction_sheet.dart';
import 'transaction_detail_sheet.dart';

enum _Direction { all, moneyIn, moneyOut }

/// Every transaction, grouped by day, with search and filters. New SMS
/// transactions slide in at the top while the screen is open.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  static const _pageSize = 40;
  final _db = TransactionDatabase();
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  List<TransactionModel> _items = [];
  final Set<int> _fresh = {};
  bool _loading = true;
  bool _hasMore = true;
  bool _fetching = false;

  _Direction _direction = _Direction.all;
  String? _category;
  TransactionSource? _source;
  DateTimeRange? _range;
  SmsPermissionState? _permission;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _loadMore();
    });
    _reload();
    _checkPermission();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    if (!ref.read(settingsProvider).isHost) return;
    final s = await SmsListenerService().checkPermissionStatus();
    if (mounted) setState(() => _permission = s);
  }

  TransactionDirection? get _dirArg => switch (_direction) {
        _Direction.moneyIn => TransactionDirection.moneyIn,
        _Direction.moneyOut => TransactionDirection.moneyOut,
        _Direction.all => null,
      };

  Future<List<TransactionModel>> _query({TransactionModel? after}) => _db.getFilteredTransactions(
        direction: _dirArg,
        category: _category,
        source: _source,
        startDate: _range?.start,
        endDate: _range == null ? null : DateTime(_range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59),
        search: _search.text,
        beforeTimestamp: after?.timestamp,
        beforeId: after?.id,
        limit: _pageSize,
      );

  Future<void> _reload({bool markNew = false}) async {
    final previous = _items.map((t) => t.id).toSet();
    final list = await _query();
    if (!mounted) return;
    setState(() {
      if (markNew && previous.isNotEmpty) {
        _fresh.addAll(list.where((t) => t.id != null && !previous.contains(t.id)).map((t) => t.id!));
      }
      _items = list;
      _hasMore = list.length == _pageSize;
      _loading = false;
    });
    if (_fresh.isNotEmpty) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(_fresh.clear);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_fetching || !_hasMore || _items.isEmpty) return;
    _fetching = true;
    final more = await _query(after: _items.last);
    _fetching = false;
    if (!mounted) return;
    setState(() {
      _items.addAll(more);
      _hasMore = more.length == _pageSize;
    });
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _reload);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
    );
    if (picked != null) {
      setState(() => _range = picked);
      _reload();
    }
  }

  Future<void> _pickCategory() async {
    final picked = await showRFSheet<String>(
      context,
      builder: (ctx) => _OptionList(
        title: 'Category',
        options: Categories.names,
        selected: _category,
      ),
    );
    if (picked == null) return;
    setState(() => _category = picked.isEmpty ? null : picked);
    _reload();
  }

  Future<void> _pickSource() async {
    final picked = await showRFSheet<String>(
      context,
      builder: (ctx) => _OptionList(
        title: 'Account',
        options: TransactionSource.values.where((s) => s != TransactionSource.unknown).map((s) => s.label).toList(),
        selected: _source?.label,
      ),
    );
    if (picked == null) return;
    setState(() => _source = picked.isEmpty ? null : TransactionSource.values.firstWhere((s) => s.label == picked));
    _reload();
  }

  bool get _hasFilters => _direction != _Direction.all || _category != null || _source != null || _range != null;

  void _clearFilters() {
    setState(() {
      _direction = _Direction.all;
      _category = null;
      _source = null;
      _range = null;
    });
    _reload();
  }

  Future<void> _requestSms() async {
    final s = await SmsListenerService().requestPermissions();
    if (s == SmsPermissionState.permanentlyDenied) {
      await ph.openAppSettings();
      return;
    }
    if (s == SmsPermissionState.granted) {
      SmsListenerService().startListening();
      final added = await SmsListenerService().importExistingInbox();
      ref.read(settingsProvider.notifier).markInboxImported();
      ref.bumpData();
      if (mounted) showToast(context, 'Imported $added transactions from your inbox');
    }
    _checkPermission();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dataVersionProvider, (_, __) => _reload(markNew: true));
    final c = context.rf;

    // Group by local day.
    final groups = <DateTime, List<TransactionModel>>{};
    for (final t in _items) {
      final d = DateTime(t.timestamp.year, t.timestamp.month, t.timestamp.day);
      groups.putIfAbsent(d, () => []).add(t);
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add a cash transaction',
        onPressed: () => showAddTransactionSheet(context),
        child: const Icon(Icons.add_rounded),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _reload,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, Space.md),
                  child: Text('Activity', style: context.text.headlineMedium),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.page),
                  child: TextField(
                    controller: _search,
                    onChanged: _onSearch,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search people, shops, codes',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                _reload();
                              },
                            ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.sm),
                    children: [
                      for (final d in _Direction.values) ...[
                        ChoiceChip(
                          label: Text(switch (d) {
                            _Direction.all => 'All',
                            _Direction.moneyIn => 'Money in',
                            _Direction.moneyOut => 'Money out',
                          }),
                          selected: _direction == d,
                          onSelected: (_) {
                            setState(() => _direction = d);
                            _reload();
                          },
                        ),
                        const Gap(Space.sm),
                      ],
                      _FilterChip(label: _category ?? 'Category', active: _category != null, onTap: _pickCategory),
                      const Gap(Space.sm),
                      _FilterChip(label: _source?.label ?? 'Account', active: _source != null, onTap: _pickSource),
                      const Gap(Space.sm),
                      _FilterChip(
                        label: _range == null ? 'Dates' : '${Fmt.shortDate(_range!.start)} – ${Fmt.shortDate(_range!.end)}',
                        active: _range != null,
                        onTap: _pickRange,
                      ),
                      if (_hasFilters) ...[
                        const Gap(Space.sm),
                        ActionChip(
                          label: const Text('Clear'),
                          avatar: const Icon(Icons.close_rounded, size: 16),
                          onPressed: _clearFilters,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_permission != null && _permission != SmsPermissionState.granted)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
                    child: RFCard(
                      color: c.tint(c.warning, 0.1),
                      child: Row(children: [
                        IconBadge(Icons.sms_failed_rounded, color: c.warning),
                        const Gap(Space.md),
                        Expanded(
                          child: Text('SMS access is off, so new M-PESA and bank messages aren\'t tracked.',
                              style: context.text.bodyMedium),
                        ),
                        TextButton(onPressed: _requestSms, child: const Text('Turn on')),
                      ]),
                    ),
                  ),
                ),
              if (_loading)
                const SliverToBoxAdapter(child: SkeletonList())
              else if (_items.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: _hasFilters || _search.text.isNotEmpty ? Icons.search_off_rounded : Icons.receipt_long_rounded,
                    title: _hasFilters || _search.text.isNotEmpty ? 'Nothing matches' : 'No transactions yet',
                    message: _hasFilters || _search.text.isNotEmpty
                        ? 'Try another search or clear the filters.'
                        : 'They appear as M-PESA and bank SMS arrive. You can also import a statement or add cash spending.',
                    actionLabel: _hasFilters ? 'Clear filters' : null,
                    onAction: _hasFilters ? _clearFilters : null,
                  ),
                )
              else
                SliverList.builder(
                  itemCount: groups.length + (_hasMore ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == groups.length) {
                      return const Padding(
                        padding: EdgeInsets.all(Space.xl),
                        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                      );
                    }
                    final day = groups.keys.elementAt(i);
                    final txs = groups[day]!;
                    final net = txs.fold<double>(0, (s, t) => s + t.signedAmount);
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      DayHeader(day: day, net: net),
                      for (final t in txs)
                        TransactionTile(
                          tx: t,
                          highlight: _fresh.contains(t.id),
                          onTap: () => showTransactionDetail(context, t),
                        ),
                    ]);
                  },
                ),
              const SliverToBoxAdapter(child: Gap(96)),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _FilterChip({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label),
        const Gap(Space.xs),
        const Icon(Icons.expand_more_rounded, size: 16),
      ]),
      selected: active,
      onSelected: (_) => onTap(),
    );
  }
}

class _OptionList extends StatelessWidget {
  final String title;
  final List<String> options;
  final String? selected;
  const _OptionList({required this.title, required this.options, this.selected});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: Text(title, style: context.text.titleLarge),
          ),
          ListTile(
            title: const Text('Any'),
            trailing: selected == null ? Icon(Icons.check_rounded, color: c.brand) : null,
            onTap: () => Navigator.pop(context, ''),
          ),
          for (final o in options)
            ListTile(
              leading: Categories.names.contains(o)
                  ? IconBadge(CategoryVisual.of(o).icon, color: CategoryVisual.of(o).color, size: 34)
                  : null,
              title: Text(o),
              trailing: selected == o ? Icon(Icons.check_rounded, color: c.brand) : null,
              onTap: () => Navigator.pop(context, o),
            ),
        ],
      ),
    );
  }
}
