import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import '../../core/theme.dart';
import '../../shared/widgets/flow_ribbon_background.dart';
import 'database/portfolio_db.dart';
import 'services/stock_price_service.dart';
import 'models/holding.dart';
import 'add_holding_screen.dart';

class PortfolioScreen extends StatefulWidget {
  const PortfolioScreen({super.key});

  @override
  State<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends State<PortfolioScreen> {
  final PortfolioDatabase _db = PortfolioDatabase();
  final StockPriceService _priceService = StockPriceService();
  final _currencyFormat = NumberFormat.currency(symbol: 'KES ', decimalDigits: 2);

  bool _loading = true;
  String? _priceError;
  List<Holding> _holdings = [];
  Map<String, double> _livePrices = {}; // ticker -> current price

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _priceError = null;
    });

    final holdings = await _db.getAllHoldings();
    Map<String, double> prices = {};

    if (holdings.isNotEmpty) {
      try {
        final quotes = await _priceService.fetchAllQuotes();
        prices = {for (final q in quotes) q.tickerSymbol.toUpperCase(): q.price};
      } catch (e) {
        _priceError = e is StockPriceException ? e.message : 'Could not load live prices: $e';
      }
    }

    if (!mounted) return;
    setState(() {
      _holdings = holdings;
      _livePrices = prices;
      _loading = false;
    });
  }

  Future<void> _deleteHolding(Holding h) async {
    if (h.id == null) return;
    await _db.deleteHolding(h.id!);
    if (!mounted) return;
    setState(() => _holdings.removeWhere((x) => x.id == h.id));
  }

  Future<void> _openAddHolding() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AddHoldingScreen()),
    );
    if (added == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final totalCurrentValue = _holdings.fold<double>(0, (sum, h) {
      final price = _livePrices[h.tickerSymbol.toUpperCase()];
      return sum + (price != null ? price * h.sharesOwned : 0);
    });
    final totalCostBasis = _holdings.fold<double>(
        0, (sum, h) => sum + (h.costBasis ?? 0));
    final totalGainLoss = totalCurrentValue - totalCostBasis;
    final hasAnyCostBasis = _holdings.any((h) => h.costBasis != null);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Portfolio'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAddHolding,
        backgroundColor: AppColors.flow,
        child: const Icon(Icons.add, color: AppColors.ink),
      ),
      body: FlowRibbonBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.flow))
            : RefreshIndicator(
          color: AppColors.flow,
          onRefresh: _load,
          child: _holdings.isEmpty
              ? _buildEmptyState(context)
              : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_priceError != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.alert.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(_priceError!,
                      style: const TextStyle(color: AppColors.alert, fontSize: 13)),
                ),
              if (hasAnyCostBasis)
                _SummaryCard(
                  totalCurrentValue: totalCurrentValue,
                  totalGainLoss: totalGainLoss,
                  currencyFormat: _currencyFormat,
                ).animate().fadeIn(duration: 350.ms),
              const SizedBox(height: 16),
              ..._holdings.map((h) => _HoldingTile(
                key: ValueKey(h.id),
                holding: h,
                livePrice: _livePrices[h.tickerSymbol.toUpperCase()],
                currencyFormat: _currencyFormat,
                onDelete: () => _deleteHolding(h),
              )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.trending_up, size: 64, color: AppColors.textMuted.withOpacity(0.2)),
                  const SizedBox(height: 16),
                  Text('No holdings yet.', style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text('Tap + to add an NSE stock you own.',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final double totalCurrentValue;
  final double totalGainLoss;
  final NumberFormat currencyFormat;

  const _SummaryCard({
    required this.totalCurrentValue,
    required this.totalGainLoss,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    final positive = totalGainLoss >= 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total portfolio value', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(currencyFormat.format(totalCurrentValue),
                style: AppTheme.amountStyle(size: 28, color: AppColors.flow)),
          ),
          const SizedBox(height: 6),
          Text(
            '${positive ? '+' : ''}${currencyFormat.format(totalGainLoss)} overall',
            style: TextStyle(color: positive ? AppColors.flow : AppColors.alert, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _HoldingTile extends StatelessWidget {
  final Holding holding;
  final double? livePrice;
  final NumberFormat currencyFormat;
  final VoidCallback onDelete;

  const _HoldingTile({
    super.key,
    required this.holding,
    required this.livePrice,
    required this.currencyFormat,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final currentValue = livePrice != null ? livePrice! * holding.sharesOwned : null;
    final gainLoss = (currentValue != null && holding.costBasis != null)
        ? currentValue - holding.costBasis!
        : null;

    return Dismissible(
      key: ValueKey('dismiss-${holding.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: AppColors.alert, borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => onDelete(),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(holding.tickerSymbol,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(holding.companyName,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text('${holding.sharesOwned.toStringAsFixed(0)} shares',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      currentValue != null ? currencyFormat.format(currentValue) : 'No price',
                      style: AppTheme.amountStyle(
                          size: 15, color: currentValue != null ? AppColors.flow : AppColors.textMuted),
                    ),
                  ),
                  if (gainLoss != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${gainLoss >= 0 ? '+' : ''}${currencyFormat.format(gainLoss)}',
                      style: TextStyle(
                          fontSize: 12, color: gainLoss >= 0 ? AppColors.flow : AppColors.alert),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}