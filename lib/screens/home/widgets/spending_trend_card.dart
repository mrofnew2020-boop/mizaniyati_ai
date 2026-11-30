import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/db/database_helper.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/glass.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_helper.dart';
import '../../../providers/app_state.dart';
import '../../../providers/expense_provider.dart';

class _DayValue {
  final DateTime day;
  final double value;
  const _DayValue(this.day, this.value);
}

/// رسم مصغّر لاتجاه الصرف: آخر ٧ أيام أو الفترة الحالية.
class SpendingTrendCard extends StatefulWidget {
  const SpendingTrendCard({super.key});

  @override
  State<SpendingTrendCard> createState() => _SpendingTrendCardState();
}

class _SpendingTrendCardState extends State<SpendingTrendCard> {
  int _mode = 0; // 0 = آخر ٧ أيام، 1 = الفترة الحالية
  List<_DayValue> _days = [];
  String _loadedKey = '';
  bool _loading = true;

  AppPalette get pal => context.palette;

  Future<void> _load(String key, int payDay) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime start;
    if (_mode == 0) {
      start = DateTime(today.year, today.month, today.day - 6);
    } else {
      start = DateHelper.currentPeriod(payDay).$1;
      start = DateTime(start.year, start.month, start.day);
      if (start.isAfter(today)) start = today;
    }

    final totals = await DatabaseHelper.instance.getDailyTotals(start, today, null);
    final list = <_DayValue>[];
    for (var d = start;
        !d.isAfter(today);
        d = DateTime(d.year, d.month, d.day + 1)) {
      list.add(_DayValue(d, totals[DateTime(d.year, d.month, d.day)] ?? 0));
    }

    if (!mounted || _loadedKey != key) return;
    setState(() {
      _days = list;
      _loading = false;
    });
  }

  void _setMode(int m) {
    if (_mode == m) return;
    setState(() => _mode = m);
  }

  @override
  Widget build(BuildContext context) {
    final total = context.watch<ExpenseProvider>().periodTotal;
    final payDay = context.watch<AppState>().payDay;

    // نعيد التحميل عند تغيّر النمط أو إجمالي المصروفات أو يوم الراتب
    final key = '$_mode|$total|$payDay';
    if (key != _loadedKey) {
      _loadedKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(key, payDay));
    }

    final sum = _days.fold<double>(0, (s, d) => s + d.value);
    final avg = _days.isEmpty ? 0.0 : sum / _days.length;
    var peak = 0.0;
    for (final d in _days) {
      if (d.value > peak) peak = d.value;
    }

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('اتجاه الصرف',
                    style: TextStyle(
                        color: pal.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              _modeButton('٧ أيام', 0),
              const SizedBox(width: 6),
              _modeButton('الفترة', 1),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _stat('المجموع', sum),
              _stat('المتوسط اليومي', avg),
              _stat('أعلى يوم', peak),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 120,
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : (sum <= 0
                    ? Center(
                        child: Text('لا مصروفات في هذه الفترة',
                            style:
                                TextStyle(color: pal.textMuted, fontSize: 12)))
                    : _chart(peak)),
          ),
        ],
      ),
    );
  }

  Widget _modeButton(String label, int m) {
    final selected = _mode == m;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _setMode(m),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? pal.primaryBlue.withOpacity(0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: selected ? pal.primaryBlue : pal.hairline),
        ),
        child: Text(label,
            style: TextStyle(
                color: selected ? pal.primaryBlue : pal.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _stat(String label, double v) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: pal.textMuted, fontSize: 11)),
          const SizedBox(height: 2),
          Text(CurrencyFormatter.formatShort(v),
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _chart(double peak) {
    final n = _days.length;
    final labelEvery = n <= 7 ? 1 : (n / 6).ceil();
    final barWidth = n <= 7 ? 16.0 : (n <= 16 ? 9.0 : 5.0);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        minY: 0,
        maxY: peak * 1.25,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          show: true,
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (value, meta) {
                final i = value.toInt();
                if (i < 0 || i >= n) return const SizedBox();
                if (i % labelEvery != 0 && i != n - 1) return const SizedBox();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${_days[i].day.day}',
                      style: TextStyle(color: pal.textMuted, fontSize: 10)),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (group) => pal.cardElevated,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final d = _days[group.x];
              return BarTooltipItem(
                '${DateHelper.formatArabic(d.day)}\n${CurrencyFormatter.format(rod.toY)}',
                TextStyle(
                    color: pal.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12),
              );
            },
          ),
        ),
        barGroups: [
          for (int i = 0; i < n; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: _days[i].value,
                  width: barWidth,
                  borderRadius: BorderRadius.circular(4),
                  color: _days[i].day == today
                      ? pal.primaryBlue
                      : pal.primaryPink.withOpacity(0.75),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
