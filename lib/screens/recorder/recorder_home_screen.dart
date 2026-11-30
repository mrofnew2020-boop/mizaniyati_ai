import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../services/export_import_service.dart';
import '../shared/widgets/app_drawer.dart';
import '../shared/widgets/expense_entry_sheet.dart';

class RecorderHomeScreen extends StatefulWidget {
  const RecorderHomeScreen({super.key});

  @override
  State<RecorderHomeScreen> createState() => _RecorderHomeScreenState();
}

class _RecorderHomeScreenState extends State<RecorderHomeScreen> {
  bool _initialLoad = true;

  AppPalette get pal => context.palette;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  Future<void> _loadAll() async {
    final appState = context.read<AppState>();

    await Future.wait([
      context.read<CategoryProvider>().load(),
      context.read<ExpenseProvider>().load(appState.payDay),
    ]);

    if (mounted) {
      setState(() => _initialLoad = false);
    }
  }

  Future<void> _exportMyExpenses() async {
    final appState = context.read<AppState>();
    final (start, end) = DateHelper.currentPeriod(appState.payDay);

    final file = await ExportImportService().exportPeriod(
      memberName: appState.userName,
      start: start,
      end: end,
      roleHint: appState.role,
    );

    if (mounted) {
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'تصدير مصروفاتي',
      );
    }
  }

  Future<void> _showQuickAdd() async {
    final appState = context.read<AppState>();

    await ExpenseEntrySheet.show(
      context,
      memberName: appState.userName,
    );

    if (mounted) {
      await _loadAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = context.watch<ExpenseProvider>();
    final today = DateHelper.toDbDate(DateTime.now());

    final todayExpenses =
        expense.recentExpenses.where((item) => item.date == today).toList();

    final todayTotal = todayExpenses.fold<double>(
      0,
      (sum, item) => sum + item.amount,
    );

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: const Text('مسجّل المصروفات'),
        actions: [
          IconButton(
            icon: Icon(Icons.share, color: pal.primaryBlue),
            onPressed: _exportMyExpenses,
            tooltip: 'إرسال مصروفاتي للمدير',
          ),
        ],
      ),
      body: _initialLoad
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadAll,
              color: pal.primaryBlue,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [pal.cardElevated, pal.card],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: pal.primaryPink.withOpacity(0.3),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: pal.primaryPink.withOpacity(0.1),
                            blurRadius: 20,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text(
                            'إجمالي مصروفات اليوم',
                            style: TextStyle(
                              color: pal.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            CurrencyFormatter.formatShort(todayTotal),
                            style: TextStyle(
                              color: pal.primaryPink,
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'مصروفات اليوم',
                      style: TextStyle(
                        color: pal.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (todayExpenses.isEmpty)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text('لم تسجل أي مصروف اليوم'),
                        ),
                      )
                    else
                      ...todayExpenses.map(_expenseTile),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showQuickAdd,
        backgroundColor: pal.primaryPink,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text(
          'مصروف جديد',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _expenseTile(Expense expense) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pal.isLight
              ? pal.divider
              : Colors.white.withOpacity(0.05),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: pal.primaryPink.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.receipt_long,
              color: pal.primaryPink,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.categoryNameSnapshot,
                  style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (expense.note != null && expense.note!.isNotEmpty)
                  Text(
                    expense.note!,
                    style: TextStyle(
                      color: pal.textMuted,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            CurrencyFormatter.formatShort(expense.amount),
            style: TextStyle(
              color: pal.primaryPink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
