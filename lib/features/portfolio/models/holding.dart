class Holding {
  final int? id;
  final String tickerSymbol;
  final String companyName;
  final double sharesOwned;
  final double? purchasePricePerShare;
  final DateTime addedAt;

  const Holding({
    this.id,
    required this.tickerSymbol,
    required this.companyName,
    required this.sharesOwned,
    this.purchasePricePerShare,
    required this.addedAt,
  });

  double? get costBasis =>
      purchasePricePerShare == null ? null : purchasePricePerShare! * sharesOwned;

  Map<String, dynamic> toMap() => {
    'id': id,
    'ticker_symbol': tickerSymbol,
    'company_name': companyName,
    'shares_owned': sharesOwned,
    'purchase_price_per_share': purchasePricePerShare,
    'added_at': addedAt.millisecondsSinceEpoch,
  };

  factory Holding.fromMap(Map<String, dynamic> map) => Holding(
    id: map['id'] as int?,
    tickerSymbol: map['ticker_symbol'] as String,
    companyName: map['company_name'] as String,
    sharesOwned: (map['shares_owned'] as num).toDouble(),
    purchasePricePerShare: (map['purchase_price_per_share'] as num?)?.toDouble(),
    addedAt: DateTime.fromMillisecondsSinceEpoch(map['added_at'] as int),
  );

  Holding copyWith({
    int? id,
    String? tickerSymbol,
    String? companyName,
    double? sharesOwned,
    double? purchasePricePerShare,
    DateTime? addedAt,
  }) {
    return Holding(
      id: id ?? this.id,
      tickerSymbol: tickerSymbol ?? this.tickerSymbol,
      companyName: companyName ?? this.companyName,
      sharesOwned: sharesOwned ?? this.sharesOwned,
      purchasePricePerShare: purchasePricePerShare ?? this.purchasePricePerShare,
      addedAt: addedAt ?? this.addedAt,
    );
  }
}

class StockQuote {
  final String tickerSymbol;
  final String? companyName;
  final double price;

  const StockQuote({required this.tickerSymbol, this.companyName, required this.price});
}