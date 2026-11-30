import 'dart:async';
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
import '../../../services/expense_service.dart';
import '../../../services/wallet_service.dart';

class ExpenseSaveResult {
  final CapStatus? status;
  final String categoryName;
  const ExpenseSaveResult({required this.status, required this.categoryName});
}

/// نافذة إضافة/تعديل مصروف (للمدير والمسجِّل).
/// خانتا «المسحوب من النقدية» و«الباقي بالمحافظ» تظهران للمدير فقط.
class ExpenseEntrySheet {
  ExpenseEntrySheet._();

  /// existing = null للإضافة، وإلا للتعديل. ترجع null إذا أُغلقت دون حفظ.
  static Future<ExpenseSaveResult?> show(BuildContext context,
      {Expense? existing}) {
    final pal = context.palette;
    final cats = context.read<CategoryProvider>().categories;
    if (cats.isEmpty) return Future.value(null);
    final provider = context.read<ExpenseProvider>();
    final appState = context.read<AppState>();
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
        userName: appState.userName,
        showCash: appState.isManager,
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
  final bool showCash;
  final Expense? existing;

  const _EntryBody({
    required this.pal,
    required this.cats,
    required this.provider,
    required this.userName,
    required this.showCash,
    required this.existing,
  });

  @override
  State<_EntryBody> createState() => _EntryBodyState();
}

class _EntryBodyState extends State<_EntryBody> {
  static const _lastCatKey = 'last_category_id';

  final _walletSvc = WalletService();
  final _expSvc = ExpenseService();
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

  Timer? _debounce;
  List<double> _quickAmounts = [];
  int? _suggestedCatId;

  AppPalette get pal => widget.pal;
  bool get _isEdit => widget.existing != null;

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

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
    if (widget.showCash) _loadWallets();
    if (!_isEdit) {
      _noteCtrl.addListener(_onNoteChanged);
      _loadLastCategory();
    }
  }

  // تذكّر آخر تصنيف مستخدم، ثم تحميل المبالغ السريعة له
  Future<void> _loadLastCategory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getInt(_lastCatKey);
      if (mounted && id != null && id != _catId &&
          widget.cats.any((c) => c.id == id)) {
        setState(() => _catId = id);
      }
    } catch (_) {}
    _loadQuickAmounts();
  }

  Future<void> _loadQuickAmounts() async {
    final id = _catId;
    if (id == null || _isEdit) return;
    final list = await _expSvc.frequentAmounts(id);
    if (!mounted || _catId != id) return;
    setState(() => _quickAmounts = list);
  }

  void _onNoteChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _computeSuggestion);
  }

  // اقتراح تصنيف من الملاحظة: من مصروفات سابقة أولاً، ثم من تطابق اسم التصنيف
  Future<void> _computeSuggestion() async {
    final note = _noteCtrl.text.trim();
    if (note.length < 2) {
      if (mounted && _suggestedCatId != null) {
        setState(() => _suggestedCatId = null);
      }
      return;
    }
    int? id = await _expSvc.suggestCategoryId(note);
    if (id != null && !widget.cats.any((c) => c.id == id)) id = null;
    if (id == null) {
      for (final c in widget.cats) {
        if (c.name.contains(note) || note.contains(c.name)) {
          id = c.id;
          break;
        }
      }
    }
    if (!mounted || _noteCtrl.text.trim() != note) return;
    setState(() => _suggestedCatId = id);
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
    _debounce?.cancel();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _cashCtrl.dispose();
    for (final c in _walletCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: _isEdit ? DateTime(2100) : DateTime(now.year, now.month, now.day),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;

    final amount = _parse(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغ المصروف');
      return;
    }

    double? cash = widget.existing?.cashWithdrawn;
    final balances = <int, double>{};
    if (widget.showCash) {
      cash = null;
      if (_cashCtrl.text.trim().isNotEmpty) {
        cash = _parse(_cashCtrl.text);
        if (cash == null || cash < 0) {
          setState(() => _error = 'المسحوب من النقدية غير صالح');
          return;
        }
      }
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
        date: _date,
        note: note,
        memberName: widget.userName,
        cashWithdrawn: cash,
        walletBalances: balances,
      );
      // تذكّر هذا التصنيف للمرة القادمة
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_lastCatKey, cat.id!);
      } catch (_) {}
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
        // إن لم تكتمل قراءة المحافظ (أو كان المستخدم مسجِّلاً) لا نمسّ أرصدتها
        walletBalances: (widget.showCash && _walletsLoaded) ? balances : null,
      );
    }

    if (!mounted) return;
    Navigator.pop(
        context, ExpenseSaveResult(status: status, categoryName: cat.name));
  }

  Widget _quickAmountsRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('الأكثر استخداماً:',
              style: TextStyle(color: pal.textMuted, fontSize: 12)),
          for (final a in _quickAmounts)
            ActionChip(
              label: Text(_fmt(a)),
              onPressed: () {
                final t = _fmt(a);
                _amountCtrl.value = TextEditingValue(
                  text: t,
                  selection: TextSelection.collapsed(offset: t.length),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _suggestionChip() {
    final name =
        widget.cats.firstWhere((c) => c.id == _suggestedCatId).name;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ActionChip(
          avatar: Icon(Icons.auto_awesome, size: 16, color: pal.primaryBlue),
          label: Text('اقتراح التصنيف: $name'),
          onPressed: () {
            setState(() {
              _catId = _suggestedCatId;
              _suggestedCatId = null;
            });
            _loadQuickAmounts();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final showSuggestion = !_isEdit &&
        _suggestedCatId != null &&
        _suggestedCatId != _catId &&
        widget.cats.any((c) => c.id == _suggestedCatId);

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
            Text(_isEdit ? 'تعديل المصروف' : 'إضافة مصروف',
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
            if (!_isEdit && _quickAmounts.isNotEmpty) _quickAmountsRow(),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: _catId,
              dropdownColor: pal.cardElevated,
              items: widget.cats
                  .map((c) =>
                      DropdownMenuItem(value: c.id, child: Text(c.name)))
                  .toList(),
              onChanged: (v) {
                setState(() => _catId = v);
                _loadQuickAmounts();
              },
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
            if (showSuggestion) _suggestionChip(),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.calendar_today)),
                child: Text(
                    '${DateHelper.formatArabic(_date)}'
                    '${_sameDay(_date, now) ? ' (اليوم)' : ''}',
                    style: TextStyle(color: pal.textPrimary)),
              ),
            ),
            if (!_isEdit) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('اليوم'),
                    selected: _sameDay(_date, now),
                    onSelected: (_) => setState(() => _date = DateTime.now()),
                  ),
                  ChoiceChip(
                    label: const Text('أمس'),
                    selected: _sameDay(_date, yesterday),
                    onSelected: (_) => setState(() => _date = yesterday),
                  ),
                ],
              ),
            ],
            if (widget.showCash) ...[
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
                      Icon(
                          _walletsOpen ? Icons.expand_less : Icons.expand_more,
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
                            child:
                                CircularProgressIndicator(strokeWidth: 2))),
                  )
                else
                  for (final w in _wallets) ...[
                    TextField(
                      controller: _walletCtrls[w.id!],
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: InputDecoration(
                          hintText: 'باقي ${w.name}',
                          prefixIcon: const Icon(
                              Icons.account_balance_wallet_outlined)),
                    ),
                    const SizedBox(height: 10),
                  ],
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
