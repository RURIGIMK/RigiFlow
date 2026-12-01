import 'package:flutter/material.dart';

/// Icon and hue for each category. Hues are chosen to stay distinct on
/// both themes and are used consistently in tiles, charts and budgets.
class CategoryVisual {
  final IconData icon;
  final Color color;
  const CategoryVisual(this.icon, this.color);

  static const _map = <String, CategoryVisual>{
    'Food & Groceries': CategoryVisual(Icons.restaurant_rounded, Color(0xFFFFA94D)),
    'Transport': CategoryVisual(Icons.directions_car_rounded, Color(0xFF5CC8FF)),
    'Airtime & Data': CategoryVisual(Icons.wifi_rounded, Color(0xFF9B8CFF)),
    'Bills & Utilities': CategoryVisual(Icons.bolt_rounded, Color(0xFFFFD43B)),
    'Rent': CategoryVisual(Icons.home_rounded, Color(0xFFFF8787)),
    'Savings': CategoryVisual(Icons.savings_rounded, Color(0xFF7AA2FF)),
    'Shopping': CategoryVisual(Icons.shopping_bag_rounded, Color(0xFFF783AC)),
    'Health': CategoryVisual(Icons.favorite_rounded, Color(0xFFFF6B6B)),
    'Entertainment': CategoryVisual(Icons.movie_rounded, Color(0xFFDA77F2)),
    'Education': CategoryVisual(Icons.school_rounded, Color(0xFF63E6BE)),
    'Family & Friends': CategoryVisual(Icons.people_alt_rounded, Color(0xFFFFC078)),
    'Salary & Income': CategoryVisual(Icons.payments_rounded, Color(0xFF34D399)),
    'Loans & Credit': CategoryVisual(Icons.account_balance_rounded, Color(0xFFFF922B)),
    'Fees & Charges': CategoryVisual(Icons.receipt_rounded, Color(0xFFADB5BD)),
    'Transfers': CategoryVisual(Icons.swap_horiz_rounded, Color(0xFF74C0FC)),
    'Uncategorized': CategoryVisual(Icons.category_rounded, Color(0xFF868E96)),
  };

  static CategoryVisual of(String category) => _map[category] ?? _map['Uncategorized']!;
}
