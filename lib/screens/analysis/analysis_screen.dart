import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/db/database_helper.dart';
import '../../core/utils/category_style.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense_category.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';

/// مصروفات تصنيف واحد يومياً كما قرأناها من القاعدة.
class _Raw {
  final String name;
  final Map<DateTime, double> daily = {};
  _Raw(this.name);
}

/// خط تصنيف واحد في الرسم وصفّه في الجدول.
class _Series {
  final int id; // 0 = غير مصنف
  final String name;
  final Color color;
  final Map<DateTime, double> daily;
  final double total;
  final double prevTotal;
  const _Series({
    required this.id,
    required this.name,
    required this.color,
    required this.daily,
    required this.total,
    required this.prevTotal,
  });
}

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _startDate = _dateOnly(DateTime.now().subtract(const Duration(days: 30)));
  DateTime _endDate = _dateOnly(DateTime.now());
  int? _selectedCategoryId;

  bool _variableOnly = true; // المتغيرة فقط (الافتراضي)
  bool _cumulative = true; // تراكمي (الافتراضي)
  final Set<int> _hidden = {}; // خطوط أخفاها المستخدم بالضغط على صفها

  Map<int, _Raw> _cur = {}; // الفترة المختارة
  Map<int, _Raw> _prev = {}; // فترة سابقة بنفس الطول
  List<DateTime> _days = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;

  Future<Map<int, _Raw>> _queryByCategory(DateTime s, DateTime e) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.rawQuery(
      'SELECT category_id AS cid, date, SUM(amount) AS total, '
      'MAX(category_name_snapshot) AS nm '
      'FROM expenses WHERE date >= ? AND date <= ? '
      'GROUP BY category_id, date',
      [DateHelper.toDbDate(s), DateHelper.toDbDate(e)],
    );
    final out = <int, _Raw>{};
    for (final r in rows) {
      final id = (r['cid'] as num?)?.toInt() ?? 0;
      final raw = out.putIfAbsent(id, () => _Raw((r['nm'] as String?) ?? ''));
      final d = DateTime.parse(r['date'] as String);
      raw.daily[_dateOnly(d)] = (r['total'] as num).toDouble();
    }
    return out;
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final s = _dateOnly(_startDate);
    final e = _dateOnly(_endDate);
    if (e.isBefore(s)) {
      if (mounted) {
        setState(() {
          _cur = {};
          _prev = {};
          _days = [];
          _loading = false;
        });
      }
      return;
    }
    final n = _daysBetween(s, e) + 1;
    final prevEnd = DateTime(s.year, s.month, s.day - 1);
    final prevStart = DateTime(prevEnd.year, prevEnd.month, prevEnd.day - (n - 1));

    final cur = await _queryByCategory(s, e);
    final prev = await _queryByCategory(prevStart, prevEnd);
    final days = List.generate(n, (i) => DateTime(s.year, s.month, s.day + i));

    if (mounted) {
      setState(() {
        _cur = cur;
        _prev = prev;
        _days = days;
        _loading = false;
      });
    }
  }

  Future<void> _pickDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = _dateOnly(picked);
        } else {
          _endDate = _dateOnly(picked);
        }
      });
      _loadData();
    }
  }

  static double _sum(Iterable<double> v) => v.fold(0.0, (a, b) => a + b);

  /// سلاسل كل التصنيفات (بعد فلتر المتغيرة/الكل) مرتبة تنازلياً بالإجمالي.
  List<_Series> _buildSeries(CategoryProvider cp) {
    final out = <_Series>[];
    _cur.forEach((id, raw) {
      final cat = id == 0 ? null : cp.byId(id);
      if (_variableOnly && cat != null && cat.isFixed) return;
      final total = _sum(raw.daily.values);
      if (total <= 0) return;
      final style = CategoryStyle.resolve(cp,
          categoryId: id == 0 ? null : id, fallbackName: raw.name);
      out.add(_Series(
        id: id,
        name: cat?.name ?? (id == 0 || raw.name.isEmpty ? 'غير مصنف' : raw.name),
        color: style.color,
        daily: raw.daily,
        total: total,
        prevTotal: _sum(_prev[id]?.daily.values ?? const <double>[]),
      ));
    });
    out.sort((a, b) => b.total.compareTo(a.total));
    return out;
  }

  /// إجمالي الفترة السابقة لكل ما يمرّ من فلتر المتغيرة/الكل.
  double _prevFilteredTotal(CategoryProvider cp) {
    var t = 0.0;
    _prev.forEach((id, raw) {
      final cat = id == 0 ? null : cp.byId(id);
      if (_variableOnly && cat != null && cat.isFixed) return;
      t += _sum(raw.daily.values);
    });
    return t;
  }

  List<double> _valuesFor(Map<DateTime, double> daily, List<DateTime> days) {
    var run = 0.0;
    return [
      for (final d in days)
        _cumulative ? (run += (daily[d] ?? 0)) : (daily[d] ?? 0),
    ];
  }

  static String _amt(double v) {
    if (v.abs() >= 1000000) return '${(v / 1000000).toStringAsFixed(1)} مليون';
    if (v.abs() >= 1000) return '${(v / 1000).toStringAsFixed(1)} ألف';
    return v.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    final cp = context.watch<CategoryProvider>();
    final cats = cp.categories;
    final appState = context.watch<AppState>();
    final multi = _selectedCategoryId == null;
    final series = multi ? _buildSeries(cp) : <_Series>[];

    return Scaffold(
      appBar: AppBar(title: const Text('التحليل')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _dateFilterBtn('من', _startDate, () => _pickDate(true)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _dateFilterBtn('إلى', _endDate, () => _pickDate(false)),
                ),
              ],
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<int?>(
              value: _selectedCategoryId,
              dropdownColor: pal.cardElevated,
              decoration: const InputDecoration(
                hintText: 'كل التصنيفات',
                prefixIcon: Icon(Icons.filter_list),
                labelText: 'تصفية حسب التصنيف',
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('كل التصنيفات')),
                ...cats.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))),
              ],
              onChanged: (v) {
                setState(() => _selectedCategoryId = v);
              },
            ),

            const SizedBox(height: 12),
            if (multi)
              _chipRow('نوع المصروف', [
                ('المتغيرة فقط', _variableOnly, () => setState(() => _variableOnly = true)),
                ('الكل', !_variableOnly, () => setState(() => _variableOnly = false)),
              ]),
            if (multi) const SizedBox(height: 6),
            _chipRow('العرض', [
              ('تراكمي', _cumulative, () => setState(() => _cumulative = true)),
              ('يومي', !_cumulative, () => setState(() => _cumulative = false)),
            ]),

            const SizedBox(height: 20),
            Text(
              multi ? 'منحنيات المصروفات حسب التصنيف' : 'منحنى المصروفات',
              style: TextStyle(color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),

            Container(
              height: multi ? 290 : 250,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: pal.card,
                borderRadius: BorderRadius.circular(20),
              ),
              child: _chartArea(multi, series),
            ),

            if (multi && !_loading && series.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('ترتيب الأكثر استنزافاً',
                  style: TextStyle(color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('اضغط على أي صف لإظهار خطه في المنحنى أو إخفائه',
                  style: TextStyle(color: pal.textMuted, fontSize: 11)),
              const SizedBox(height: 10),
              _buildTable(series, _prevFilteredTotal(cp)),
            ],

            const SizedBox(height: 32),
            Text('مراقبة سقوف المصروفات المتغيرة', style: TextStyle(color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            _buildCapsMonitoring(cats, appState),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _chipRow(String label, List<(String, bool, VoidCallback)> items) {
    return Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(label, style: TextStyle(color: pal.textSecondary, fontSize: 12)),
        ),
        Expanded(
          child: Wrap(
            spacing: 8,
            children: [
              for (final it in items)
                ChoiceChip(
                  label: Text(it.$1),
                  selected: it.$2,
                  onSelected: (_) => it.$3(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chartArea(bool multi, List<_Series> series) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_days.isEmpty) {
      return Center(child: Text('تاريخ البداية بعد تاريخ النهاية', style: TextStyle(color: pal.textSecondary)));
    }
    if (multi) {
      if (series.isEmpty) {
        return Center(child: Text('لا توجد بيانات في هذه الفترة', style: TextStyle(color: pal.textSecondary)));
      }
      final visible = series.where((s) => !_hidden.contains(s.id)).toList();
      if (visible.isEmpty) {
        return Center(child: Text('كل الخطوط مخفية، اضغط على صف في الجدول لإظهاره', style: TextStyle(color: pal.textSecondary), textAlign: TextAlign.center));
      }
      final topIds = series.take(5).map((s) => s.id).toSet();
      return _buildMultiChart(visible, topIds);
    }
    final daily = _cur[_selectedCategoryId]?.daily ?? <DateTime, double>{};
    if (daily.isEmpty) {
      return Center(child: Text('لا توجد بيانات في هذه الفترة', style: TextStyle(color: pal.textSecondary)));
    }
    return _buildSingleChart(daily);
  }

  Widget _dateFilterBtn(String label, DateTime date, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: pal.cardElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.divider),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_today, color: pal.primaryBlue, size: 16),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: pal.textMuted, fontSize: 10)),
                Text(DateHelper.formatArabic(date), style: TextStyle(color: pal.textPrimary, fontSize: 13)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  FlTitlesData _titlesData(List<DateTime> dates) {
    final interval = (dates.length / 4).ceilToDouble();
    return FlTitlesData(
      show: true,
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 50,
          getTitlesWidget: (value, meta) {
            if (value == meta.max || value == 0) return const SizedBox();
            return Text(CurrencyFormatter.formatShort(value), style: TextStyle(color: pal.textMuted, fontSize: 10));
          },
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 30,
          interval: interval < 1 ? 1 : interval,
          getTitlesWidget: (value, meta) {
            final index = value.toInt();
            if (index < 0 || index >= dates.length) return const SizedBox();
            return Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(DateHelper.formatShort(dates[index]), style: TextStyle(color: pal.textMuted, fontSize: 10)),
            );
          },
        ),
      ),
    );
  }

  FlGridData get _grid => FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (value) => FlLine(color: pal.divider.withOpacity(0.5), strokeWidth: 1),
      );

  // ===== الرسم متعدد الخطوط: خط لكل تصنيف بلونه =====
  Widget _buildMultiChart(List<_Series> visible, Set<int> topIds) {
    final days = _days;
    final bars = <LineChartBarData>[];
    var maxY = 0.0;

    for (final s in visible) {
      final vals = _valuesFor(s.daily, days);
      for (final v in vals) {
        if (v > maxY) maxY = v;
      }
      final top = topIds.contains(s.id);
      bars.add(LineChartBarData(
        spots: [for (var i = 0; i < vals.length; i++) FlSpot(i.toDouble(), vals[i])],
        isCurved: true,
        curveSmoothness: 0.2,
        preventCurveOverShooting: true,
        color: top ? s.color : s.color.withOpacity(0.5),
        barWidth: top ? 3 : 1.5,
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
      ));
    }
    if (maxY <= 0) maxY = 1;

    return LineChart(
      LineChartData(
        gridData: _grid,
        titlesData: _titlesData(days),
        borderData: FlBorderData(show: false),
        minY: 0,
        maxY: maxY * 1.15,
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (spot) => pal.cardElevated,
            tooltipBorder: BorderSide(color: pal.primaryBlue, width: 1),
            getTooltipItems: (spots) {
              // نعرض أعلى ٤ خطوط فقط عند نقطة اللمس حتى لا يطول المربع
              final order = [...spots]..sort((a, b) => b.y.compareTo(a.y));
              final shown = order.take(4).map((s) => s.barIndex).toSet();
              var first = true;
              return spots.map((sp) {
                if (!shown.contains(sp.barIndex)) return null;
                final s = visible[sp.barIndex];
                final idx = sp.x.toInt().clamp(0, days.length - 1);
                final head = first ? '${DateHelper.formatArabic(days[idx])}\n' : '';
                first = false;
                return LineTooltipItem(
                  '$head${s.name}: ${_amt(sp.y)}',
                  TextStyle(color: s.color, fontWeight: FontWeight.bold, fontSize: 11),
                );
              }).toList();
            },
          ),
        ),
        lineBarsData: bars,
      ),
    );
  }

  // ===== رسم تصنيف واحد (بنفس الشكل القديم) =====
  Widget _buildSingleChart(Map<DateTime, double> daily) {
    final dates = _cumulative
        ? _days
        : (daily.keys.toList()..sort());
    if (dates.isEmpty) return const SizedBox();

    final vals = _cumulative
        ? _valuesFor(daily, dates)
        : [for (final d in dates) daily[d] ?? 0.0];
    final spots = [for (var i = 0; i < vals.length; i++) FlSpot(i.toDouble(), vals[i])];
    var maxY = vals.reduce((a, b) => a > b ? a : b);
    if (maxY <= 0) maxY = 1;

    return LineChart(
      LineChartData(
        gridData: _grid,
        titlesData: _titlesData(dates),
        borderData: FlBorderData(show: false),
        minY: 0,
        maxY: maxY * 1.2,
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (spot) => pal.cardElevated,
            tooltipBorder: BorderSide(color: pal.primaryBlue, width: 1),
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final date = dates[spot.x.toInt().clamp(0, dates.length - 1)];
                return LineTooltipItem(
                  '${DateHelper.formatArabic(date)}\n${CurrencyFormatter.format(spot.y)}',
                  TextStyle(color: pal.textPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                );
              }).toList();
            },
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.3,
            preventCurveOverShooting: true,
            gradient: pal.primaryGradient,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: dates.length <= 40,
              getDotPainter: (spot, percent, barData, index) {
                return FlDotCirclePainter(
                  radius: 4,
                  color: pal.primaryPink,
                  strokeWidth: 2,
                  strokeColor: Colors.white,
                );
              },
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [
                  pal.primaryBlue.withOpacity(0.3),
                  pal.primaryBlue.withOpacity(0.0),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===== جدول الترتيب التنازلي =====
  Widget _trendCell(double cur, double prev) {
    if (prev <= 0) {
      if (cur <= 0) return Text('-', style: TextStyle(color: pal.textMuted, fontSize: 11));
      return Text('جديد', style: TextStyle(color: pal.primaryBlue, fontSize: 11, fontWeight: FontWeight.w700));
    }
    final ch = (cur - prev) / prev * 100;
    if (ch.abs() < 5) {
      return Text('▬ ${ch.abs().round()}%', style: TextStyle(color: pal.textMuted, fontSize: 11));
    }
    final up = ch > 0;
    return Text(
      '${up ? '▲' : '▼'} ${ch.abs().round()}%',
      style: TextStyle(
        color: up ? pal.danger : pal.success,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildTable(List<_Series> series, double prevFilteredTotal) {
    final total = _sum(series.map((s) => s.total));
    final headStyle = TextStyle(color: pal.textMuted, fontSize: 11, fontWeight: FontWeight.w600);

    Widget header() => Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              SizedBox(width: 22, child: Text('#', style: headStyle)),
              const SizedBox(width: 14),
              Expanded(child: Text('التصنيف', style: headStyle)),
              SizedBox(width: 62, child: Text('الإجمالي', style: headStyle, textAlign: TextAlign.center)),
              SizedBox(width: 62, child: Text('النسبة', style: headStyle, textAlign: TextAlign.center)),
              SizedBox(width: 58, child: Text('الاتجاه', style: headStyle, textAlign: TextAlign.center)),
            ],
          ),
        );

    Widget row(int rank, _Series s) {
      final hidden = _hidden.contains(s.id);
      final pct = total <= 0 ? 0.0 : s.total / total;
      return InkWell(
        onTap: () => setState(() {
          if (hidden) {
            _hidden.remove(s.id);
          } else {
            _hidden.add(s.id);
          }
        }),
        child: Opacity(
          opacity: hidden ? 0.4 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: pal.divider.withOpacity(0.5))),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text('$rank', style: TextStyle(color: pal.textSecondary, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(left: 4, right: 0),
                  decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pal.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                SizedBox(
                  width: 62,
                  child: Text(_amt(s.total), textAlign: TextAlign.center, style: TextStyle(color: pal.textPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                SizedBox(
                  width: 62,
                  child: Column(
                    children: [
                      Text('${(pct * 100).toStringAsFixed(0)}%', style: TextStyle(color: pal.textSecondary, fontSize: 11)),
                      const SizedBox(height: 3),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: pct.clamp(0.0, 1.0),
                          minHeight: 4,
                          backgroundColor: pal.cardElevated,
                          valueColor: AlwaysStoppedAnimation(s.color),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 58, child: Center(child: _trendCell(s.total, s.prevTotal))),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.divider),
      ),
      child: Column(
        children: [
          header(),
          for (var i = 0; i < series.length; i++) row(i + 1, series[i]),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: pal.cardElevated,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
            ),
            child: Row(
              children: [
                const SizedBox(width: 36),
                Expanded(
                  child: Text('الإجمالي', style: TextStyle(color: pal.textPrimary, fontSize: 13, fontWeight: FontWeight.w800)),
                ),
                SizedBox(
                  width: 62,
                  child: Text(_amt(total), textAlign: TextAlign.center, style: TextStyle(color: pal.textPrimary, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 62),
                SizedBox(width: 58, child: Center(child: _trendCell(total, prevFilteredTotal))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Text(
              'الاتجاه: مقارنة بالفترة السابقة لها مباشرة وبنفس عدد الأيام (${_days.length} يوماً)',
              style: TextStyle(color: pal.textMuted, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCapsMonitoring(List<ExpenseCategory> cats, AppState appState) {
    int daysRemaining = 30; // افتراضي
    
    final variableCatsWithCap = cats.where((c) => !c.isFixed && c.hasCap).toList();
    
    if (variableCatsWithCap.isEmpty) {
      return Text('لا توجد مصروفات متغيرة لها سقف', style: TextStyle(color: pal.textSecondary, fontSize: 13));
    }

    return Column(
      children: variableCatsWithCap.map((cat) {
        final expProvider = context.watch<ExpenseProvider>();
        final currentTotal = expProvider.categoryTotals[cat.id] ?? 0;
        final remaining = cat.cap! - currentTotal;
        final dailyAllowance = remaining / daysRemaining;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: pal.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: remaining < 0 ? pal.danger : pal.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(cat.name, style: TextStyle(color: pal.textPrimary, fontWeight: FontWeight.bold)),
                  Text(
                    'السقف: ${CurrencyFormatter.formatShort(cat.cap!)}',
                    style: TextStyle(color: pal.textSecondary, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (currentTotal / cat.cap!).clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: pal.cardElevated,
                  valueColor: AlwaysStoppedAnimation(remaining < 0 ? pal.danger : pal.primaryPink),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    remaining < 0 ? 'تجاوزت السقف بمبلغ ${CurrencyFormatter.formatShort(remaining.abs())}' : 'المتبقي: ${CurrencyFormatter.formatShort(remaining)}',
                    style: TextStyle(color: remaining < 0 ? pal.danger : pal.success, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                  if (remaining > 0)
                    Text(
                      'المتاح يومياً: ${CurrencyFormatter.formatShort(dailyAllowance)}',
                      style: TextStyle(color: pal.primaryBlue, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
