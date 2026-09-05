import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../models/holding.dart';

class StockPriceException implements Exception {
  final String message;
  StockPriceException(this.message);
  @override
  String toString() => message;
}

class StockPriceService {
  static const _host = 'nairobi-stock-exchange-nse.p.rapidapi.com';
  static const _baseUrl = 'https://$_host';

  Map<String, String> get _headers {
    final key = dotenv.env['RAPIDAPI_KEY'];
    if (key == null || key.isEmpty) {
      throw StockPriceException('Missing RAPIDAPI_KEY — check your .env file.');
    }
    return {
      'Content-Type': 'application/json',
      'x-rapidapi-host': _host,
      'x-rapidapi-key': key,
    };
  }

  /// The exact response shape isn't publicly documented, so this parses
  /// defensively across a few plausible field-name variants. If none
  /// match, the raw response body is included in the thrown exception —
  /// that lets us see the real shape and correct the parser precisely
  /// instead of guessing again.
  Future<List<StockQuote>> fetchAllQuotes() async {
    final uri = Uri.parse('$_baseUrl/stocks');
    late http.Response response;
    try {
      response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    } catch (e) {
      throw StockPriceException('Network request failed: $e');
    }

    if (response.statusCode != 200) {
      throw StockPriceException(
          'API returned status ${response.statusCode}: ${_truncate(response.body)}');
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (e) {
      throw StockPriceException('Response was not valid JSON: ${_truncate(response.body)}');
    }

    final List<dynamic> items = decoded is List
        ? decoded
        : (decoded is Map && decoded['data'] is List)
        ? decoded['data'] as List
        : (decoded is Map && decoded['stocks'] is List)
        ? decoded['stocks'] as List
        : throw StockPriceException(
        'Unrecognized response shape: ${_truncate(response.body)}');

    final quotes = <StockQuote>[];
    for (final item in items) {
      if (item is! Map) continue;
      final ticker = _firstNonNull(item, ['symbol', 'ticker', 'code']);
      final name = _firstNonNull(item, ['name', 'company', 'company_name']);
      final priceRaw = _firstNonNull(item, ['price', 'last', 'close', 'current_price']);
      final price = double.tryParse(priceRaw?.toString() ?? '');
      if (ticker == null || price == null) continue;
      quotes.add(StockQuote(
          tickerSymbol: ticker.toString(), companyName: name?.toString(), price: price));
    }

    if (quotes.isEmpty) {
      throw StockPriceException(
          'No usable quotes parsed from response: ${_truncate(response.body)}');
    }
    return quotes;
  }

  Future<StockQuote?> fetchQuote(String tickerSymbol) async {
    final all = await fetchAllQuotes();
    try {
      return all.firstWhere((q) => q.tickerSymbol.toUpperCase() == tickerSymbol.toUpperCase());
    } catch (_) {
      return null;
    }
  }

  dynamic _firstNonNull(Map item, List<String> keys) {
    for (final k in keys) {
      if (item.containsKey(k) && item[k] != null) return item[k];
    }
    return null;
  }

  String _truncate(String s) => s.length > 300 ? '${s.substring(0, 300)}...' : s;
}