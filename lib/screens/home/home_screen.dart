import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/glass.dart';
import '../../core/db/database_helper.dart';
import '../../core/utils/category_style.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/daily_budget.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/income_provider.dart';
import '../../providers/profile_provider.dart'; // تمت الإضافة
import '../../services/alerts_service.dart';
import '../analysis/analysis_screen.dart';
import '../expenses/expense_history_screen.dart';
import '../income/income_screen.dart';
import '../shared/widgets/app_drawer.dart';
import '../shared/widgets/expense_entry_sheet.dart';
import '../shared/widgets/glass_bottom_nav.dart';
import 'widgets/balance_ring.dart';
import 'widgets/spending_trend_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  List<AlertItem> _alerts = []; // تنبيهات قاعدة البيانات (الدخل/السقوف...)
  List<AlertItem> _visibleAlerts = []; // الكل بما فيها تنبيه الميزانية اليومية
  Timer? _dataDebounce;
  ExpenseProvider? _expProv;
  IncomeProvider? _incProv;
  bool _initialLoad = true;
  DateTime? _firstFixedDate; // يُستخدم فقط في الحساب القديم

  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get p => context.palette;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAll();
      // أي إضافة/تعديل/حذف للدخل أو المصروف من أي شاشة يُحدّث التنبيهات
      if (!mounted) return;
      _expProv = context.read<ExpenseProvider>()..addListener(_onDataChanged);
      _incProv = context.read<IncomeProvider>()..addListener(_onDataChanged);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dataDebounce?.cancel();
    _expProv?.removeListener(_onDataChanged);
    _incProv?.removeListener(_onDataChanged);
    super.dispose();
  }

  /// عند عودة التطبيق من الخلفية (قد يكون اليوم أو الفترة تغيّر).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !_initialLoad) {
      _loadAll();
    }
  }

  void _onDataChanged() {
    _dataDebounce?.cancel();
    _dataDebounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      _firstFixedDate = await DatabaseHelper.instance.getFirstFixedIncomeDate();
      await _refreshAlerts();
    });
  }

  Future<void> _loadAll() async {
    final appState = context.read<AppState>();
    // تحميل بيانات الملف الشخصي أيضاً
    await context.read<ProfileProvider>().load(); 
    
    await Future.wait([
      context.read<CategoryProvider>().load(),
      context.read<IncomeProvider>().load(appState.payDay),
      context.read<ExpenseProvider>().load(appState.payDay),
    ]);
    
    _firstFixedDate = await DatabaseHelper.instance.getFirstFixedIncomeDate();
    await _refreshAlerts();
    
    if (mounted) setState(() => _initialLoad = false);
  }

  /// الميزانية اليومية الآمنة وبياناتها (مصروف اليوم وميزانية بداية اليوم).
  DailyBudgetInfo? _dailyInfo(
      AppState appState, double income, ExpenseProvider expense) {
    final spentToday =
        DailyBudgetCalculator.spentOn(expense.periodExpenses, DateTime.now());
    return DailyBudgetCalculator.compute(
      payDay: appState.payDay,
      untilPeriodEnd: appState.budgetUntilPeriodEnd,
      income: income,
      periodExpense: expense.periodTotal,
      spentToday: spentToday,
      firstFixedDate: _firstFixedDate,
    );
  }

  /// يدمج تنبيه الميزانية اليومية مع باقي التنبيهات مرتبةً حسب الخطورة.
  List<AlertItem> _mergeAlerts(AlertItem? daily) {
    final all = [if (daily != null) daily, ..._alerts];
    // فرز مستقر: الأخطر أولاً مع بقاء الترتيب الأصلي للمتساوي
    final indexed = all.asMap().entries.toList()
      ..sort((a, b) {
        final c = b.value.severity.index.compareTo(a.value.severity.index);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  Future<void> _refreshAlerts() async {
    final alerts = await AlertsService().computeAll(context.read<AppState>().payDay);
    if (mounted) setState(() => _alerts = alerts);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final profileProvider = context.watch<ProfileProvider>(); // مراقبة الملف الشخصي
    final income = context.watch<IncomeProvider>().periodTotal;
    final expense = context.watch<ExpenseProvider>();
    final isManager = appState.isManager;
    final budgetInfo = _dailyInfo(appState, income, expense);
    final alerts = _mergeAlerts(DailyBudgetCalculator.alert(budgetInfo));
    _visibleAlerts = alerts;
    
    final imagePath = profileProvider.profile?.imagePath;

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        // إضافة الصورة إلى العنوان
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (imagePath != null && File(imagePath).existsSync())
              CircleAvatar(
                radius: 16,
                backgroundImage: FileImage(File(imagePath)),
                backgroundColor: p.cardElevated,
              )
            else
              CircleAvatar(
                radius: 16,
                backgroundColor: p.cardElevated,
                child: Icon(Icons.person, size: 18, color: p.textSecondary),
              ),
            const SizedBox(width: 10),
            const Text('ميزانيتي AI'),
          ],
        ),
        actions: [
          if (alerts.isNotEmpty)
            IconButton(
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.notifications_outlined),
                  Positioned(
                    right: -4, top: -4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: p.primaryPink, shape: BoxShape.circle),
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      child: Text('${alerts.length}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white,
                          fontSize: 9, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              onPressed: () => _showAlertsSheet(context),
            ),
        ],
      ),
      drawer: const AppDrawer(),
      bottomNavigationBar: GlassBottomNav(
        currentIndex: 0,
        onTap: (index) {
          if (index == 1) Navigator.push(context, MaterialPageRoute(builder: (_) => const IncomeScreen()));
          if (index == 2) Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseHistoryScreen()));
          if (index == 3) Navigator.push(context, MaterialPageRoute(builder: (_) => const AnalysisScreen()));
        },
        onAddTap: () => _showQuickAdd(context),
      ),
      body: _initialLoad
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadAll,
              color: p.primaryBlue,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GlassCard(
                      blur: true,
                      radius: 24,
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          BalanceRing(income: income, expense: expense.periodTotal),
                          const SizedBox(height: 20),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                _miniStat(label: 'الدخل', value: income,
                                  color: p.success, icon: Icons.arrow_downward),
                                const SizedBox(width: 10),
                                _miniStat(label: 'المصروف', value: expense.periodTotal,
                                  color: p.primaryPink, icon: Icons.arrow_upward),
                              ],
                            ),
                          ),
                          if (budgetInfo != null) ...[
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: GlassCard(
                                radius: 16,
                                tint: p.primaryBlue,
                                borderColor: p.primaryBlue.withOpacity(0.3),
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: p.primaryBlue.withOpacity(0.15),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.calendar_today, color: p.primaryBlue, size: 18),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('الميزانية اليومية الآمنة', style: TextStyle(color: p.textSecondary, fontSize: 11)),
                                          const SizedBox(height: 2),
                                          Text(
                                            budgetInfo.budget < 0 ? 'عجز' : '${CurrencyFormatter.formatShort(budgetInfo.budget)} / يوم',
                                            style: TextStyle(
                                              color: budgetInfo.budget < 0 ? p.danger : p.primaryBlue,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (budgetInfo.spentToday > 0 && budgetInfo.startOfDayBudget > 0) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'صرفت اليوم ${CurrencyFormatter.formatShort(budgetInfo.spentToday)} من ${CurrencyFormatter.formatShort(budgetInfo.startOfDayBudget)}',
                                              style: TextStyle(
                                                color: DailyBudgetCalculator.level(budgetInfo) == 2
                                                    ? p.danger
                                                    : DailyBudgetCalculator.level(budgetInfo) == 1
                                                        ? p.warning
                                                        : p.textMuted,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text('متبقي ${budgetInfo.remaining} يوماً', style: TextStyle(color: p.textMuted, fontSize: 10)),
                                        const SizedBox(height: 2),
                                        Text('من أصل ${budgetInfo.total}', style: TextStyle(color: p.textMuted, fontSize: 9)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const SpendingTrendCard(),
                    if (alerts.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text('التنبيهات', style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      ...alerts.take(3).map(_alertCard),
                    ],
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Text('آخر المصروفات', style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                        const Spacer(),
                        if (isManager)
                          TextButton(
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseHistoryScreen())),
                            child: const Text('عرض الكل')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (expense.recentExpenses.isEmpty)
                      _emptyCard('لم تسجل أي مصروف بعد')
                    else
                      ...expense.recentExpenses.take(5).map(_expenseTile),
                    const SizedBox(height: 120),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _miniStat({required String label, required double value, required Color color, required IconData icon}) {
    return Expanded(
      child: GlassCard(
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(color: p.textSecondary, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Text(CurrencyFormatter.formatShort(value), style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Widget _alertCard(AlertItem alert) {
    final color = switch (alert.severity) {
      AlertSeverity.danger => p.danger,
      AlertSeverity.warning => p.warning,
      AlertSeverity.info => p.primaryBlue,
    };
    final icon = switch (alert.severity) {
      AlertSeverity.danger => Icons.error_outline,
      AlertSeverity.warning => Icons.warning_amber_rounded,
      AlertSeverity.info => Icons.info_outline,
    };
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      radius: 14,
      tint: color,
      borderColor: color.withOpacity(0.4),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(alert.title, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(alert.message, style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _expenseTile(Expense e) {
    final style = CategoryStyle.resolve(
      context.read<CategoryProvider>(),
      categoryId: e.categoryId,
      fallbackName: e.categoryNameSnapshot,
    );
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 8),
      radius: 14,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42, height: 42,
            decoration: BoxDecoration(
              color: style.color.withOpacity(0.18),
              borderRadius: BorderRadius.circular(12)),
            child: Icon(style.icon, color: style.color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.categoryNameSnapshot, style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                if (e.note != null && e.note!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(e.note!, style: TextStyle(color: p.primaryBlue, fontSize: 11, fontStyle: FontStyle.italic)),
                ],
                const SizedBox(height: 2),
                Text(DateHelper.formatArabic(DateTime.parse(e.date)), style: TextStyle(color: p.textMuted, fontSize: 11)),
              ],
            ),
          ),
          Text(CurrencyFormatter.formatShort(e.amount), style: TextStyle(color: p.primaryPink, fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _emptyCard(String msg) => GlassCard(
        width: double.infinity,
        radius: 16,
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.inbox_outlined, color: p.textMuted, size: 42),
            const SizedBox(height: 8),
            Text(msg, style: TextStyle(color: p.textSecondary, fontSize: 13)),
          ],
        ),
      );

  void _showAlertsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('كل التنبيهات', style: TextStyle(color: p.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            ..._visibleAlerts.map(_alertCard),
          ],
        ),
      ),
    );
  }

  Future<void> _showQuickAdd(BuildContext context) async {
    final appState = context.read<AppState>();
    final levelBefore = DailyBudgetCalculator.level(_dailyInfo(
        appState, context.read<IncomeProvider>().periodTotal,
        context.read<ExpenseProvider>()));
    final result = await ExpenseEntrySheet.show(context);
    if (result == null || !mounted) return;
    await _loadAll();
    final status = result.status;
    if (status != null && status.exceeded && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: p.warning,
        content: Text('تنبيه: تجاوزت سقف ${result.categoryName} — الفائض ${(status.currentTotal - status.cap).toStringAsFixed(0)} ج.م')));
    }
    if (!mounted) return;
    // تنبيه فوري إذا عبر مصروف اليوم عتبة الميزانية اليومية بهذه العملية
    final infoAfter = _dailyInfo(
        context.read<AppState>(), context.read<IncomeProvider>().periodTotal,
        context.read<ExpenseProvider>());
    if (DailyBudgetCalculator.level(infoAfter) > levelBefore) {
      final a = DailyBudgetCalculator.alert(infoAfter)!;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor:
            a.severity == AlertSeverity.danger ? p.danger : p.warning,
        content: Text('${a.title} — ${a.message}')));
    }
  }
}
