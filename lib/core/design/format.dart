import 'package:intl/intl.dart';

/// Money and date formatting used everywhere, so "KES 1,250" looks the
/// same on every screen.
class Fmt {
  static final _kes0 = NumberFormat.currency(locale: 'en_KE', symbol: 'KES ', decimalDigits: 0);
  static final _kes2 = NumberFormat.currency(locale: 'en_KE', symbol: 'KES ', decimalDigits: 2);
  static final _num0 = NumberFormat.decimalPattern('en_KE');
  static final _compact = NumberFormat.compactCurrency(locale: 'en_KE', symbol: 'KES ', decimalDigits: 1);

  /// "KES 1,250" (whole shillings) or "KES 1,250.50" when [cents].
  static String kes(num v, {bool cents = false}) => cents ? _kes2.format(v) : _kes0.format(v);

  /// "+KES 1,250" / "−KES 1,250" with a true minus sign.
  static String signedKes(num v, {bool cents = false}) => '${v < 0 ? '−' : '+'}${kes(v.abs(), cents: cents)}';

  /// "KES 1.2M" for large figures in tight spaces.
  static String compactKes(num v) => v.abs() < 100000 ? kes(v) : _compact.format(v);

  static String number(num v) => _num0.format(v);

  static String percent(double fraction, {int decimals = 0}) => '${(fraction * 100).toStringAsFixed(decimals)}%';

  static final _day = DateFormat('EEE d MMM');
  static final _dayShort = DateFormat('d MMM');
  static final _time = DateFormat('h:mm a');
  static final _month = DateFormat('MMMM yyyy');
  static final _monthShort = DateFormat('MMM');

  static String dayLabel(DateTime d, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff < 7 && diff > 0) return DateFormat('EEEE').format(d);
    return d.year == n.year ? _day.format(d) : DateFormat('EEE d MMM yyyy').format(d);
  }

  static String shortDate(DateTime d) => _dayShort.format(d);
  static String time(DateTime d) => _time.format(d);
  static String month(DateTime d) => _month.format(d);
  static String monthShort(DateTime d) => _monthShort.format(d);

  /// "in 3 days", "today", "2 days ago".
  static String relativeDays(int days) {
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days == -1) return 'yesterday';
    return days > 0 ? 'in $days days' : '${-days} days ago';
  }

  static String greeting(DateTime now) {
    final h = now.hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }
}
