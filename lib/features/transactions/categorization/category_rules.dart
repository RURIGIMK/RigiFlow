import '../models/category.dart';

/// Keyword → category rules for Kenyan merchants and billers.
///
/// Short keywords (4 characters or fewer) only match as whole words, so
/// "BAR" no longer swallows "BARAKA" and "SHA" doesn't hit "SHAH".
/// The user's own corrections (see `CategoryOverrides`) always win over
/// these rules.
class CategoryRules {
  static const Map<String, List<String>> _keywordMap = {
    'Loans & Credit': [
      'FULIZA', 'OD LOAN', 'OVERDRAW', 'LOAN', 'TALA', 'ZENKA', 'HUSTLER FUND',
      'MSHIKAMANO', 'OKASH', 'BRANCH', 'KCB M-PESA LOAN', 'M-SHWARI LOAN',
    ],
    'Food & Groceries': [
      'NAIVAS', 'CARREFOUR', 'QUICKMART', 'CHANDARANA', 'TUSKYS', 'CLEANSHELF',
      'MAJID', 'SUPERMARKET', 'BUTCHERY', 'RESTAURANT', 'CAFE', 'HOTEL', 'EATERY',
      'KFC', 'JAVA', 'PIZZA', 'FOOD', 'BAKERY', 'GROCER', 'MART', 'KITCHEN',
      'DOMINOS', 'BURGER', 'CHICKEN', 'GLOVO', 'UBER EATS',
    ],
    'Transport': [
      'UBER', 'BOLT', 'LITTLE CAB', 'MATATU', 'SGR', 'SHELL', 'TOTALENERGIES',
      'TOTAL', 'RUBIS', 'OLA ENERGY', 'PETROL', 'FUEL', 'PARKING', 'GARAGE',
      'SPARES', 'FARE', 'TAXI', 'KENYA RAILWAYS', 'EASY COACH', 'MASH',
    ],
    'Airtime & Data': ['AIRTIME', 'SAFARICOM DATA', 'BUNDLES', 'TOPUP', 'TOP UP', 'SAFARICOM HOME'],
    'Bills & Utilities': [
      'KPLC', 'KENYA POWER', 'NAIROBI WATER', 'DSTV', 'GOTV', 'ZUKU',
      'JAMII TELECOM', 'FAIBA', 'STARTIMES', 'ELECTRICITY', 'WATER', 'WASREB',
      'INTERNET', 'WIFI', 'FIBER', 'FIBRE', 'NCWSC', 'E-CITIZEN', 'ECITIZEN',
    ],
    'Savings': [
      'M-SHWARI', 'MSHWARI', 'ZIIDI', 'KCB M-PESA', 'MALI', 'SACCO', 'MMF',
      'MONEY MARKET', 'LOCK SAVINGS', 'CIC ', 'SANLAM', 'ETICA', 'CYTONN',
    ],
    'Health': [
      'HOSPITAL', 'CLINIC', 'PHARMACY', 'CHEMIST', 'NHIF', 'SHA', 'SHIF',
      'MEDICAL', 'DOCTOR', 'DENTAL', 'LAB', 'AGA KHAN', 'NAIROBI HOSP',
    ],
    'Education': [
      'SCHOOL', 'UNIVERSITY', 'COLLEGE', 'HELB', 'ACADEMY', 'TUITION', 'BOOKS',
      'TEXTBOOK', 'KNEC',
    ],
    'Shopping': [
      'JUMIA', 'KILIMALL', 'MASOKO', 'SHOP', 'STORE', 'BOUTIQUE', 'FASHION',
      'ELECTRONICS', 'HARDWARE', 'LC WAIKIKI', 'MR PRICE', 'DECATHLON',
    ],
    'Entertainment': [
      'CINEMA', 'MOVIE', 'NETFLIX', 'SHOWMAX', 'SPOTIFY', 'YOUTUBE', 'BETTING',
      'SPORTPESA', 'BETIKA', 'ODIBETS', 'MOZZART', 'CLUB', 'BAR', 'LOUNGE',
    ],
    'Rent': ['RENT', 'LANDLORD', 'HOUSING', 'ESTATE', 'APARTMENTS'],
    'Fees & Charges': ['CHARGE', 'FEE', 'COMMISSION', 'EXCISE', 'TAX', 'KRA'],
  };

  static final Map<String, RegExp> _shortKeywordPatterns = {};

  static bool _matches(String upper, String keyword) {
    if (keyword.length > 4) return upper.contains(keyword);
    final re = _shortKeywordPatterns.putIfAbsent(
      keyword,
      () => RegExp('(^|[^A-Z0-9])${RegExp.escape(keyword.trim())}(\$|[^A-Z0-9])'),
    );
    return re.hasMatch(upper);
  }

  static String categorize(String? counterparty) {
    if (counterparty == null || counterparty.trim().isEmpty) {
      return Categories.uncategorized;
    }
    final upper = counterparty.toUpperCase();
    for (final entry in _keywordMap.entries) {
      for (final keyword in entry.value) {
        if (_matches(upper, keyword)) return entry.key;
      }
    }
    return Categories.uncategorized;
  }

  /// Normalises a counterparty into the key used to remember a user's
  /// category correction: upper-case, digits and punctuation removed,
  /// so "JOHN DOE 0712345678" and "John Doe" share one rule.
  static String? matchKey(String? counterparty) {
    if (counterparty == null) return null;
    final key = counterparty
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return key.isEmpty ? null : key;
  }
}
