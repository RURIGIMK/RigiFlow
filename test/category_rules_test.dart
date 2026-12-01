import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/transactions/categorization/category_rules.dart';

void main() {
  test('keywords map to categories', () {
    expect(CategoryRules.categorize('NAIVAS WESTLANDS'), 'Food & Groceries');
    expect(CategoryRules.categorize('KPLC PREPAID'), 'Bills & Utilities');
    expect(CategoryRules.categorize('UBER BV'), 'Transport');
  });

  test('short keywords only match whole words', () {
    expect(CategoryRules.categorize('BARAKA WANJIRU'), 'Uncategorized');
    expect(CategoryRules.categorize('SKY BAR WESTLANDS'), 'Entertainment');
  });

  test('Fuliza is credit, not savings', () {
    expect(CategoryRules.categorize('FULIZA M-PESA'), 'Loans & Credit');
  });

  test('matchKey ignores digits and punctuation', () {
    expect(CategoryRules.matchKey('John Doe 0712345678'), CategoryRules.matchKey('JOHN DOE'));
  });
}
