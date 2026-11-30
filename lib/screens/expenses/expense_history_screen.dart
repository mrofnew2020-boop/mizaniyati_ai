import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/category_style.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../shared/widgets/expense_entry_sheet.dart';

class ExpenseHistoryScreen extends StatefulWidget {
  const ExpenseHistoryScreen({super.key});

  @override
  State<ExpenseHistoryScreen> createState() => _ExpenseHistoryScreenState();
}

class _ExpenseHistoryScreenState extends State<ExpenseHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory;
  DateTimeRange? _dateRange;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// تطبيق جميع عوامل التصفية على قائمة المصروفات
  List<Expense> _applyFilters(List<Expense> allExpenses) {
    return allExpenses.where((expense) {
      // 1) البحث النصي في الملاحظة أو اسم التصنيف
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final note = (expense.note ?? '').toLowerCase();
        final category = expense.categoryNameSnapshot.toLowerCase();
        if (!note.contains(query) && !category.contains(query)) {
          return false;
        }
      }

      // 2) التصفية حسب التصنيف
      if (_selectedCategory != null &&
          expense.categoryNameSnapshot != _selectedCategory) {
        return false;
      }

      // 3) التصفية حسب نطاق التاريخ
      if (_dateRange != null) {
        final date = DateTime.tryParse(expense.date);
        if (date == null) return false;
        final start = DateTime(
          _dateRange!.start.year,
          _dateRange!.start.month,
          _dateRange!.start.day,
        );
        final end = DateTime(
          _dateRange!.end.year,
          _dateRange!.end.month,
          _dateRange!.end.day,
        );
        final d = DateTime(date.year, date.month, date.day);
        if (d.isBefore(start) || d.isAfter(end)) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: _dateRange,
      locale: const Locale('ar'),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: context.palette.primaryBlue,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _dateRange = picked);
    }
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedCategory = null;
      _dateRange = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final expProvider = context.watch<ExpenseProvider>();
    final catProvider = context.watch<CategoryProvider>();
    final allExpenses = expProvider.periodExpenses;
    final filtered = _applyFilters(allExpenses);
    final categories = allExpenses
        .map((e) => e.categoryNameSnapshot)
        .toSet()
        .toList()
      ..sort();

    final hasActiveFilters = _searchQuery.isNotEmpty ||
        _selectedCategory != null ||
        _dateRange != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المصروفات'),
        actions: [
          if (hasActiveFilters)
            IconButton(
              icon: const Icon(Icons.filter_alt_off),
              tooltip: 'مسح التصفية',
              onPressed: _clearFilters,
            ),
        ],
      ),
      body: Column(
        children: [
          // ===== شريط البحث والتصفية =====
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              children: [
                // حقل البحث النصي
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'ابحث في الملاحظة أو التصنيف...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: pal.cardElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                  ),
                  onChanged: (value) {
                    setState(() => _searchQuery = value.trim());
                  },
                ),
                const SizedBox(height: 10),
                // صف التصنيف + التاريخ
                Row(
                  children: [
                    // القائمة المنسدلة للتصنيف
                    Expanded(
                      flex: 3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: pal.cardElevated,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            hint: Text(
                              'كل التصنيفات',
                              style: TextStyle(
                                color: pal.textMuted,
                                fontSize: 13,
                              ),
                            ),
                            value: _selectedCategory,
                            items: [
                              const DropdownMenuItem<String>(
                                value: null,
                                child: Text('كل التصنيفات'),
                              ),
                              ...categories.map(
                                (cat) => DropdownMenuItem<String>(
                                  value: cat,
                                  child: Text(
                                    cat,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() => _selectedCategory = value);
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // زر اختيار نطاق التاريخ
                    Expanded(
                      flex: 2,
                      child: InkWell(
                        onTap: _pickDateRange,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: pal.cardElevated,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.date_range,
                                size: 18,
                                color: pal.primaryBlue,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _dateRange == null
                                      ? 'التاريخ'
                                      : '${DateHelper.formatArabic(_dateRange!.start)} - ${DateHelper.formatArabic(_dateRange!.end)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: _dateRange == null
                                        ? pal.textMuted
                                        : pal.primaryBlue,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ===== قائمة المصروفات المصفاة =====
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.search_off,
                          size: 48,
                          color: pal.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          hasActiveFilters
                              ? 'لا توجد نتائج مطابقة للتصفية'
                              : 'لا توجد مصروفات مسجلة هذا الشهر',
                          style: TextStyle(color: pal.textSecondary),
                        ),
                        if (hasActiveFilters) ...[
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: _clearFilters,
                            child: const Text('مسح التصفية'),
                          ),
                        ],
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final expense = filtered[index];
                      final cash = expense.cashWithdrawn;
                      final style = CategoryStyle.resolve(
                        catProvider,
                        categoryId: expense.categoryId,
                        fallbackName: expense.categoryNameSnapshot,
                      );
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
                            onTap: () => ExpenseEntrySheet.show(
                              context,
                              existing: expense,
                            ),
                            leading: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: style.color.withOpacity(0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                style.icon,
                                color: style.color,
                                size: 22,
                              ),
                            ),
                            title: Text(
                              expense.categoryNameSnapshot,
                              style: TextStyle(
                                color: pal.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (expense.note != null &&
                                    expense.note!.isNotEmpty)
                                  Text(
                                    expense.note!,
                                    style: TextStyle(
                                      color: pal.primaryBlue,
                                      fontSize: 12,
                                    ),
                                  ),
                                Text(
                                  DateHelper.formatArabic(
                                    DateTime.parse(expense.date),
                                  ),
                                  style: TextStyle(
                                    color: pal.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                                if (cash != null && cash > 0)
                                  Text(
                                    'مسحوب من النقدية: ${CurrencyFormatter.format(cash)}',
                                    style: TextStyle(
                                      color: pal.warning,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                            trailing: Text(
                              CurrencyFormatter.formatShort(expense.amount),
                              style: TextStyle(
                                color: pal.primaryPink,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDelete(BuildContext context) async {
    final pal = context.palette;
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text(
          'حذف المصروف',
          style: TextStyle(color: pal.textPrimary),
        ),
        content: Text(
          'هل أنت متأكد من حذف هذا المصروف نهائياً؟',
          style: TextStyle(color: pal.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('حذف', style: TextStyle(color: pal.danger)),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}
