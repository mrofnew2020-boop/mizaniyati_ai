import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/db/database_helper.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense_category.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _endDate = DateTime.now();
  int? _selectedCategoryId;
  
  // تم تصحيح النوع هنا ليكون Map بدلاً من List
  Map<DateTime, double> _dailyData = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final db = DatabaseHelper.instance;
    // الدالة تعيد Map، والمتغير الآن Map، فلا يوجد أي خطأ
    final data = await db.getDailyExpenses(_startDate, _endDate, _selectedCategoryId);
    if (mounted) {
      setState(() {
        _dailyData = data;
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
          _startDate = picked;
        } else {
          _endDate = picked;
        }
      });
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<CategoryProvider>().categories;
    final appState = context.watch<AppState>();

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
                _loadData();
              },
            ),
            
            const SizedBox(height: 24),
            Text('منحنى المصروفات', style: TextStyle(color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            
            Container(
              height: 250,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: pal.card,
                borderRadius: BorderRadius.circular(20),
              ),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _dailyData.isEmpty
                      ? Center(child: Text('لا توجد بيانات في هذه الفترة', style: TextStyle(color: pal.textSecondary)))
                      : _buildChart(),
            ),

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

  Widget _buildChart() {
    final sortedDates = _dailyData.keys.toList()..sort();
    if (sortedDates.isEmpty) return const SizedBox();

    final spots = <FlSpot>[];
    for (int i = 0; i < sortedDates.length; i++) {
      spots.add(FlSpot(i.toDouble(), _dailyData[sortedDates[i]]!));
    }

    final maxY = _dailyData.values.reduce((a, b) => a > b ? a : b);

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (value) => FlLine(color: pal.divider.withOpacity(0.5), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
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
              interval: (sortedDates.length / 4).ceilToDouble().clamp(1, 10),
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= sortedDates.length) return const SizedBox();
                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(DateHelper.formatShort(sortedDates[index]), style: TextStyle(color: pal.textMuted, fontSize: 10)),
                );
              },
            ),
          ),
        ),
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
                final date = sortedDates[spot.x.toInt()];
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
            gradient: pal.primaryGradient,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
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
