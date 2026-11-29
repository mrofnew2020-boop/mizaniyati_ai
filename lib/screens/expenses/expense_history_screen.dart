import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../providers/expense_provider.dart';
import '../shared/widgets/expense_entry_sheet.dart';

class ExpenseHistoryScreen extends StatelessWidget {
  const ExpenseHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final expProvider = context.watch<ExpenseProvider>();
    final expenses = expProvider.periodExpenses;

    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المصروفات'),
      ),
      body: expenses.isEmpty
          ? Center(
              child: Text('لا توجد مصروفات مسجلة هذا الشهر',
                  style: TextStyle(color: pal.textSecondary)))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: expenses.length,
              itemBuilder: (context, index) {
                final expense = expenses[index];
                final cash = expense.cashWithdrawn;
                return Dismissible(
                  key: Key('exp_${expense.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 20),
                    decoration: BoxDecoration(
                      color: pal.danger,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  confirmDismiss: (_) => _confirmDelete(context),
                  onDismissed: (_) {
                    expProvider.deleteExpense(expense.id!);
                  },
                  child: Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      onTap: () =>
                          ExpenseEntrySheet.show(context, existing: expense),
                      leading: Container(
                        width: 44, height: 44,
                        decoration: BoxDecoration(
                          color: pal.primaryPink.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12)),
                        child: Icon(Icons.receipt_long,
                            color: pal.primaryPink, size: 22),
                      ),
                      title: Text(expense.categoryNameSnapshot,
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontWeight: FontWeight.w600)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // عرض الملاحظة إذا وجدت
                          if (expense.note != null && expense.note!.isNotEmpty)
                            Text(expense.note!,
                                style: TextStyle(
                                    color: pal.primaryBlue, fontSize: 12)),
                          Text(
                            DateHelper.formatArabic(DateTime.parse(expense.date)),
                            style: TextStyle(
                                color: pal.textMuted, fontSize: 12),
                          ),
                          if (cash != null && cash > 0)
                            Text(
                              'مسحوب من النقدية: ${CurrencyFormatter.format(cash)}',
                              style: TextStyle(
                                  color: pal.warning, fontSize: 12),
                            ),
                        ],
                      ),
                      trailing: Text(
                        CurrencyFormatter.formatShort(expense.amount),
                        style: TextStyle(
                            color: pal.primaryPink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<bool?> _confirmDelete(BuildContext context) {
    final pal = context.palette;
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('حذف المصروف',
            style: TextStyle(color: pal.textPrimary)),
        content: Text('هل أنت متأكد من حذف هذا المصروف نهائياً؟',
            style: TextStyle(color: pal.textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('حذف', style: TextStyle(color: pal.danger))),
        ],
      ),
    );
  }
}
