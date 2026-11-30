import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/date_helper.dart';
import '../../../models/expense.dart';
import '../../../models/expense_category.dart';
import '../../../models/wallet.dart';
import '../../../providers/app_state.dart';
import '../../../providers/category_provider.dart';
import '../../../providers/expense_provider.dart';
import '../../../services/expense_category_suggester.dart';
import '../../../services/wallet_service.dart';

class ExpenseSaveResult {
  final CapStatus? status;
  final String categoryName;

  const ExpenseSaveResult({
    required this.status,
    required this.categoryName,
  });
}

/// نموذج موحّد لإضافة المصروف وتعديله، ويُستخدم من شاشة المدير والمسجّل.
class ExpenseEntrySheet {
  ExpenseEntrySheet._();

  static Future<ExpenseSaveResult?> show(
    BuildContext context, {
    Expense? existing,
    String? memberName,
  }) {
    final pal = context.palette;
    final cats = context.read<CategoryProvider>().categories;

    if (cats.isEmpty) return Future.value(null);

    final provider = context.read<ExpenseProvider>();
    final appUserName = context.read<AppState>().userName;

    return showModalBottomSheet<ExpenseSaveResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _EntryBody(
        pal: pal,
        cats: cats,
        provider: provider,
        memberName: memberName ?? appUserName,
        existing: existing,
      ),
    );
  }
}

class _EntryBody extends StatefulWidget {
  final AppPalette pal;
  final List<ExpenseCategory> cats;
  final ExpenseProvider provider;
  final String memberName;
  final Expense? existing;

  const _EntryBody({
    required this.pal,
    required this.cats,
    required this.provider,
    required this.memberName,
    required this.existing,
  });

  @override
  State<_EntryBody> createState() => _EntryBodyState();
}

class _EntryBodyState extends State<_EntryBody> {
  final _walletSvc = WalletService();

  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _cashCtrl;
  final Map<int, TextEditingController> _walletCtrls = {};

  List<Wallet> _wallets = [];
  bool _walletsLoaded = false;
  bool _walletsOpen = false;
  int? _catId;
  late DateTime _date;
  bool _saving = false;
  String? _error;

  AppPalette get pal => widget.pal;
  bool get _isEdit => widget.existing != null;

  String get _lastCategoryKey =>
      'last_expense_category_${Uri.encodeComponent(widget.memberName.trim())}';

  static const List<double> _quickAmounts = [50, 100, 200, 500];

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// يدعم الأرقام العربية والفاصلة العشرية العربية.
  static double? _parse(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;

    const arabic = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < arabic.length; i++) {
      t = t.replaceAll(arabic[i], '$i');
    }

    t = t.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
    return double.tryParse(t);
  }

  @override
  void initState() {
    super.initState();

    final e = widget.existing;
    final cashWithdrawn = e?.cashWithdrawn;

    _amountCtrl = TextEditingController(text: e == null ? '' : _fmt(e.amount));
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _cashCtrl = TextEditingController(
      text: cashWithdrawn == null ? '' : _fmt(cashWithdrawn),
    );

    final wantedCategoryId = e?.categoryId;
    _catId = widget.cats.any((c) => c.id == wantedCategoryId)
        ? wantedCategoryId
        : widget.cats.first.id;

    _date = e == null ? DateTime.now() : DateTime.parse(e.date);

    if (e == null) {
      _loadLastCategory();
    }

    _loadWallets();
  }

  Future<void> _loadLastCategory() async {
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getInt(_lastCategoryKey);

    if (!mounted || savedId == null) return;

    if (widget.cats.any((c) => c.id == savedId)) {
      setState(() => _catId = savedId);
    }
  }

  Future<void> _loadWallets() async {
    final wallets = await _walletSvc.getWallets();

    Map<int, double> existingBalances = {};
    final expenseId = widget.existing?.id;
    if (expenseId != null) {
      existingBalances = await _walletSvc.getBalancesForExpense(expenseId);
    }

    if (!mounted) return;

    setState(() {
      _wallets = wallets;

      for (final wallet in wallets) {
        final balance = existingBalances[wallet.id];
        _walletCtrls[wallet.id!] = TextEditingController(
          text: balance == null ? '' : _fmt(balance),
        );
      }

      _walletsOpen = existingBalances.isNotEmpty;
      _walletsLoaded = true;
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _cashCtrl.dispose();

    for (final controller in _walletCtrls.values) {
      controller.dispose();
    }

    super.dispose();
  }

  void _suggestCategory(String note) {
    final suggestedId = ExpenseCategorySuggester.suggestCategoryId(
      note: note,
      categories: widget.cats,
    );

    if (suggestedId != null && suggestedId != _catId) {
      setState(() => _catId = suggestedId);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final lastDate = _date.isAfter(now) ? _date : now;

    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: lastDate,
      locale: const Locale('ar'),
    );

    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;

    final amount = _parse(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغًا صحيحًا للمصروف');
      return;
    }

    double? cash;
    if (_cashCtrl.text.trim().isNotEmpty) {
      cash = _parse(_cashCtrl.text);
      if (cash == null || cash < 0) {
        setState(() => _error = 'المسحوب من النقدية غير صالح');
        return;
      }
    }

    final balances = <int, double>{};

    for (final wallet in _wallets) {
      final text = _walletCtrls[wallet.id!]?.text.trim() ?? '';
      if (text.isEmpty) continue;

      final value = _parse(text);
      if (value == null || value < 0) {
        setState(() {
          _error = 'رصيد ${wallet.name} غير صالح';
          _walletsOpen = true;
        });
        return;
      }

      balances[wallet.id!] = value;
    }

    final category = widget.cats.firstWhere((c) => c.id == _catId);
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();

    setState(() {
      _saving = true;
      _error = null;
    });

    CapStatus? status;
    final existing = widget.existing;

    if (existing == null) {
      status = await widget.provider.addExpense(
        categoryId: category.id!,
        categoryName: category.name,
        amount: amount,
        date: _date,
        note: note,
        memberName: widget.memberName,
        cashWithdrawn: cash,
        walletBalances: balances,
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastCategoryKey, category.id!);
    } else {
      await widget.provider.updateExpense(
        Expense(
          id: existing.id,
          categoryId: category.id,
          categoryNameSnapshot: category.name,
          amount: amount,
          date: DateHelper.toDbDate(_date),
          note: note,
          uuid: existing.uuid,
          memberName: existing.memberName,
          createdAt: existing.createdAt,
          cashWithdrawn: cash,
        ),
        walletBalances: _walletsLoaded ? balances : null,
      );
    }

    if (!mounted) return;

    Navigator.pop(
      context,
      ExpenseSaveResult(
        status: status,
        categoryName: category.name,
      ),
    );
  }

  Widget _quickAmountButton(double amount) {
    return ActionChip(
      label: Text(_fmt(amount)),
      onPressed: () {
        setState(() {
          _amountCtrl.text = _fmt(amount);
          _amountCtrl.selection = TextSelection.collapsed(
            offset: _amountCtrl.text.length,
          );
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEdit ? 'تعديل المصروف' : 'إضافة مصروف',
              style: TextStyle(
                color: pal.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: !_isEdit,
              decoration: const InputDecoration(
                hintText: 'المبلغ',
                prefixIcon: Icon(Icons.attach_money),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: _quickAmounts.map(_quickAmountButton).toList(),
            ),

            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: _catId,
              dropdownColor: pal.cardElevated,
              items: widget.cats
                  .map(
                    (category) => DropdownMenuItem<int>(
                      value: category.id,
                      child: Text(category.name),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _catId = value),
              decoration: const InputDecoration(
                hintText: 'التصنيف',
                prefixIcon: Icon(Icons.category_outlined),
              ),
            ),

            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              onChanged: _suggestCategory,
              decoration: const InputDecoration(
                hintText: 'ملاحظات (اختياري) — مثال: تكاسي',
                prefixIcon: Icon(Icons.notes),
              ),
            ),

            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.calendar_today),
                  labelText: 'تاريخ المصروف',
                ),
                child: Text(
                  DateHelper.formatArabic(_date),
                  style: TextStyle(color: pal.textPrimary),
                ),
              ),
            ),

            const SizedBox(height: 12),
            TextField(
              controller: _cashCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                hintText: 'المسحوب من النقدية (اختياري)',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
            ),

            const SizedBox(height: 4),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _walletsOpen = !_walletsOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      color: pal.primaryBlue,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الباقي بالمحافظ (اختياري)',
                        style: TextStyle(
                          color: pal.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      _walletsOpen ? Icons.expand_less : Icons.expand_more,
                      color: pal.textSecondary,
                    ),
                  ],
                ),
              ),
            ),

            if (_walletsOpen) ...[
              Text(
                'اكتب الرصيد الفعلي المتبقي في كل محفظة بعد هذه العملية. '
                'اترك المحفظة فارغة إن لم يتغير رصيدها.',
                style: TextStyle(
                  color: pal.textMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              if (!_walletsLoaded)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                for (final wallet in _wallets) ...[
                  TextField(
                    controller: _walletCtrls[wallet.id!],
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      hintText: 'باقي ${wallet.name}',
                      prefixIcon: const Icon(
                        Icons.account_balance_wallet_outlined,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],

            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: TextStyle(
                  color: pal.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],

            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                child: Text(_isEdit ? 'حفظ التعديلات' : 'حفظ'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
