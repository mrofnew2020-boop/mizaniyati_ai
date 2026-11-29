import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/date_helper.dart';
import '../../../models/expense.dart';
import '../../../models/expense_category.dart';
import '../../../models/wallet.dart';
import '../../../providers/app_state.dart';
import '../../../providers/category_provider.dart';
import '../../../providers/expense_provider.dart';
import '../../../services/expense_service.dart';
import '../../../services/wallet_service.dart';

class ExpenseSaveResult {
  final CapStatus? status;
  final String categoryName;
  const ExpenseSaveResult({required this.status, required this.categoryName});
}

/// نافذة إضافة/تعديل مصروف، مع المسحوب من النقدية والباقي بالمحافظ.
class ExpenseEntrySheet {
  ExpenseEntrySheet._();

  /// existing = null للإضافة، وإلا للتعديل. ترجع null إذا أُغلقت دون حفظ.
  static Future<ExpenseSaveResult?> show(BuildContext context,
      {Expense? existing}) {
    final pal = context.palette;
    final cats = context.read<CategoryProvider>().categories;
    if (cats.isEmpty) return Future.value(null);
    final provider = context.read<ExpenseProvider>();
    final userName = context.read<AppState>().userName;
    return showModalBottomSheet<ExpenseSaveResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _EntryBody(
        pal: pal,
        cats: cats,
        provider: provider,
        userName: userName,
        existing: existing,
      ),
    );
  }
}

class _EntryBody extends StatefulWidget {
  final AppPalette pal;
  final List<ExpenseCategory> cats;
  final ExpenseProvider provider;
  final String userName;
  final Expense? existing;

  const _EntryBody({
    required this.pal,
    required this.cats,
    required this.provider,
    required this.userName,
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

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  // يقبل الأرقام العربية والفاصلة العشرية العربية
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
    final cw = e?.cashWithdrawn;
    _amountCtrl = TextEditingController(text: e == null ? '' : _fmt(e.amount));
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _cashCtrl = TextEditingController(text: cw == null ? '' : _fmt(cw));
    final wanted = e?.categoryId;
    _catId = widget.cats.any((c) => c.id == wanted)
        ? wanted
        : widget.cats.first.id;
    _date = e == null ? DateTime.now() : DateTime.parse(e.date);
    _loadWallets();
  }

  Future<void> _loadWallets() async {
    final wallets = await _walletSvc.getWallets();
    Map<int, double> existing = {};
    final id = widget.existing?.id;
    if (id != null) existing = await _walletSvc.getBalancesForExpense(id);
    if (!mounted) return;
    setState(() {
      _wallets = wallets;
      for (final w in wallets) {
        final v = existing[w.id];
        _walletCtrls[w.id!] =
            TextEditingController(text: v == null ? '' : _fmt(v));
      }
      _walletsOpen = existing.isNotEmpty;
      _walletsLoaded = true;
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _cashCtrl.dispose();
    for (final c in _walletCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;

    final amount = _parse(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغ المصروف');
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
    for (final w in _wallets) {
      final t = _walletCtrls[w.id!]?.text.trim() ?? '';
      if (t.isEmpty) continue;
      final v = _parse(t);
      if (v == null || v < 0) {
        setState(() {
          _error = 'رصيد ${w.name} غير صالح';
          _walletsOpen = true;
        });
        return;
      }
      balances[w.id!] = v;
    }

    final cat = widget.cats.firstWhere((c) => c.id == _catId);
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });

    CapStatus? status;
    final e = widget.existing;
    if (e == null) {
      status = await widget.provider.addExpense(
        categoryId: cat.id!,
        categoryName: cat.name,
        amount: amount,
        date: DateTime.now(),
        note: note,
        memberName: widget.userName,
        cashWithdrawn: cash,
        walletBalances: balances,
      );
    } else {
      await widget.provider.updateExpense(
        Expense(
          id: e.id,
          categoryId: cat.id,
          categoryNameSnapshot: cat.name,
          amount: amount,
          date: DateHelper.toDbDate(_date),
          note: note,
          uuid: e.uuid,
          memberName: e.memberName,
          createdAt: e.createdAt,
          cashWithdrawn: cash,
        ),
        // إن لم تكتمل قراءة المحافظ لا نمسّ أرصدتها المحفوظة
        walletBalances: _walletsLoaded ? balances : null,
      );
    }

    if (!mounted) return;
    Navigator.pop(
        context, ExpenseSaveResult(status: status, categoryName: cat.name));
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
            Text(_isEdit ? 'تعديل المصروف' : 'إضافة مصروف سريع',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: !_isEdit,
              decoration: const InputDecoration(
                  hintText: 'المبلغ', prefixIcon: Icon(Icons.attach_money)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: _catId,
              dropdownColor: pal.cardElevated,
              items: widget.cats
                  .map((c) =>
                      DropdownMenuItem(value: c.id, child: Text(c.name)))
                  .toList(),
              onChanged: (v) => setState(() => _catId = v),
              decoration: const InputDecoration(
                  hintText: 'التصنيف',
                  prefixIcon: Icon(Icons.category_outlined)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                  hintText: 'ملاحظات (اختياري)', prefixIcon: Icon(Icons.notes)),
            ),
            if (_isEdit) ...[
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.calendar_today)),
                  child: Text(DateHelper.formatArabic(_date),
                      style: TextStyle(color: pal.textPrimary)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _cashCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  hintText: 'المسحوب من النقدية (اختياري)',
                  prefixIcon: Icon(Icons.payments_outlined)),
            ),
            const SizedBox(height: 4),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _walletsOpen = !_walletsOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        color: pal.primaryBlue, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('الباقي بالمحافظ (اختياري)',
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontWeight: FontWeight.w600)),
                    ),
                    Icon(_walletsOpen ? Icons.expand_less : Icons.expand_more,
                        color: pal.textSecondary),
                  ],
                ),
              ),
            ),
            if (_walletsOpen) ...[
              Text(
                'اكتب الرصيد الفعلي المتبقي في كل محفظة بعد هذه العملية. '
                'اترك المحفظة فارغة إن لم يتغير رصيدها.',
                style: TextStyle(
                    color: pal.textMuted, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 8),
              if (!_walletsLoaded)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(
                      child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))),
                )
              else
                for (final w in _wallets) ...[
                  TextField(
                    controller: _walletCtrls[w.id!],
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        hintText: 'باقي ${w.name}',
                        prefixIcon:
                            const Icon(Icons.account_balance_wallet_outlined)),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!,
                  style: TextStyle(
                      color: pal.danger,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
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
