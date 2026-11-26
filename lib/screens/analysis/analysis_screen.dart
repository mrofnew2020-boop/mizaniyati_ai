import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/db/database_helper.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  DateTimeRange _selectedDateRange = DateTimeRange(
    start: DateTime(DateTime.now().year, DateTime.now().month, 1),
    end: DateTime.now(),
  );
  int? _selectedCategoryId;
  
  bool _isLoading = true;
  List<Map<String, dynamic>> _dailyData = [];

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    setState(() => _isLoading = true);
    try {
      final data = await DatabaseHelper.instance.getDailyExpenses(
        _selectedDateRange.start,
        _selectedDateRange.end,
        _selectedCategoryId,
      );
      setState(() {
        _dailyData = data;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Error fetching data: $e");
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: _selectedDateRange,
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.primaryPink,
              onPrimary: Colors.white,
              surface: AppColors.cardElevated,
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _selectedDateRange = picked);
      _fetchData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('التحليل البياني'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildFilters(),
            const SizedBox(height: 20),
            _isLoading 
                ? const Center(child: CircularProgressIndicator())
                : _buildChart(),
            const SizedBox(height: 30),
            _buildCapsSection(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters() {
    final categories = context.watch<CategoryProvider>().categories;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _pickDateRange,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today, color: AppColors.primaryPink, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${DateFormat('d MMM').format(_selectedDateRange.start)} - ${DateFormat('d MMM').format(_selectedDateRange.end)}',
                      style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.cardElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                value: _selectedCategoryId,
                dropdownColor: AppColors.cardElevated,
                isExpanded: true,
                icon: const Icon(Icons.filter_list, color: AppColors.primaryPink, size: 20),
                items: [
                  const DropdownMenuItem(value: null, child: Text('كل التصنيفات', style: TextStyle(fontSize: 13))),
                  ...categories.map((c) => DropdownMenuItem(
                    value: c.id, 
                    child: Text(c.name, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)
                  )),
                ],
                onChanged: (val) {
                  setState(() => _selectedCategoryId = val);
                  _fetchData();
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChart() {
    if (_dailyData.isEmpty) {
      return Container(
        height: 250,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text('لا توجد بيانات في هذه الفترة', style: TextStyle(color: AppColors.textSecondary)),
      );
    }

    int daysDifference = _selectedDateRange.end.difference(_selectedDateRange.start).inDays;
    
    List<FlSpot> spots = [];
    double maxY = 0;

    for (var data in _dailyData) {
      DateTime date = DateTime.parse(data['date']);
      double total = (data['total'] as num).toDouble();
      int dayIndex = date.difference(_selectedDateRange.start).inDays;
      
      spots.add(FlSpot(dayIndex.toDouble(), total));
      if (total > maxY) maxY = total;
    }

    maxY = maxY * 1.2; 
    if (maxY == 0) maxY = 1000;

    return Container(
      height: 300,
      padding: const EdgeInsets.only(top: 24, right: 16, left: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (value) => FlLine(
              color: AppColors.textMuted.withOpacity(0.2),
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                interval: daysDifference > 15 ? 5 : 3,
                getTitlesWidget: (value, meta) {
                  DateTime date = _selectedDateRange.start.add(Duration(days: value.toInt()));
                  return Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(
                      DateFormat('d/M').format(date),
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 45,
                getTitlesWidget: (value, meta) {
                  if (value == 0) return const SizedBox.shrink();
                  return Text(
                    CurrencyFormatter.formatInt(value).replaceAll('ج.م', ''), 
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (touchedSpot) => AppColors.cardElevated,
              getTooltipItems: (List<LineBarSpot> touchedBarSpots) {
                return touchedBarSpots.map((barSpot) {
                  DateTime date = _selectedDateRange.start.add(Duration(days: barSpot.x.toInt()));
                  return LineTooltipItem(
                    '${DateFormat('d MMMM').format(date)}\n',
                    const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                    children: [
                      TextSpan(
                        text: 'الإجمالي: ${CurrencyFormatter.formatShort(barSpot.y)}',
                        style: const TextStyle(color: AppColors.primaryPink, fontWeight: FontWeight.w600),
                      ),
                    ],
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              gradient: const LinearGradient(colors: [AppColors.primaryBlue, AppColors.primaryPink]),
              barWidth: 4,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) {
                  return FlDotCirclePainter(
                    radius: 4,
                    color: AppColors.primaryPink,
                    strokeWidth: 2,
                    strokeColor: Colors.white,
                  );
                },
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  colors: [
                    AppColors.primaryPink.withOpacity(0.3),
                    AppColors.primaryPink.withOpacity(0.0),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCapsSection() {
    final expProvider = context.watch<ExpenseProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    final cappedCategories = categories.where((c) => c.hasCap && c.id != null).toList();

    if (cappedCategories.isEmpty) return const SizedBox.shrink();

    int daysLeft = 30 - DateTime.now().day;
    if (daysLeft <= 0) daysLeft = 1; 

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'مراقبة السقوف',
          style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        ...cappedCategories.map((cat) {
          final capStatus = expProvider.capStatuses[cat.id!];
          if (capStatus == null) return const SizedBox.shrink();

          double remaining = capStatus.cap - capStatus.currentTotal;
          if (remaining < 0) remaining = 0;
          
          double dailyAvailable = remaining / daysLeft;

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(cat.name, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
                      Text(
                        'السقف: ${CurrencyFormatter.formatShort(capStatus.cap)}',
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('السقف المتبقي', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            Text(
                              CurrencyFormatter.formatShort(remaining),
                              style: TextStyle(
                                color: remaining <= 0 ? AppColors.danger : AppColors.primaryPink,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('المتاح يومياً', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            Text(
                              CurrencyFormatter.formatShort(dailyAvailable),
                              style: const TextStyle(
                                color: AppColors.primaryBlue,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: capStatus.ratio.clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: AppColors.cardElevated,
                      valueColor: AlwaysStoppedAnimation(
                        capStatus.ratio >= 1 ? AppColors.danger :
                        capStatus.ratio >= 0.85 ? AppColors.warning : AppColors.primaryPink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ],
    );
  }
}
