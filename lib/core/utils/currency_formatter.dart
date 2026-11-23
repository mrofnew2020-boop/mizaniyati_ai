import 'package:intl/intl.dart';

class CurrencyFormatter {
  CurrencyFormatter._();

  static final _fmt = NumberFormat('#,##0.00', 'en_US');
  static final _fmtInt = NumberFormat('#,##0', 'en_US');

  static String format(double amount) => '${_fmt.format(amount)} ط¬.ظ…';
  static String formatInt(double amount) => '${_fmtInt.format(amount)} ط¬.ظ…';

  static String formatShort(double amount) {
    if (amount.abs() >= 1000000) {
      return '${(amount / 1000000).toStringAsFixed(1)}M ط¬.ظ…';
    }
    if (amount.abs() >= 1000) {
      return '${(amount / 1000).toStringAsFixed(1)}K ط¬.ظ…';
    }
    return '${amount.toStringAsFixed(0)} ط¬.ظ…';
  }
}

