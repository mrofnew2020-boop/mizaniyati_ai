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
/// المدير: صف «مصدر الدفع» (كاش | محفظة | بنك).
/// المسجّل (بعد اختيار محفظته): صف «تحميل المصروف على» (كاش | محفظته).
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
        recorderWalletId: appState.isRecorder ? appState.myWalletId : null,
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
  final int? recorderWalletId; // محفظة المسجّل (null = ليست في وضع المسجّل)
  final Expense? existing;

  const _EntryBody({
    required this.pal,
    required this.cats,
    required this.provider,
    required this.userName,
    required this.showCash,
    required this.recorderWalletId,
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

  List<Wallet> _wallets = [];
  String? _paySource;
  int? _payWalletId;
  bool _sourceTouched = false; // هل غيّر المستخدم المصدر بنفسه؟
  int? _catId;
  late DateTime _date;
  bool _saving = false;
  String? _error;

  Timer? _debounce;
  List<double> _quickAmounts = [];
  int? _suggestedCatId;

  AppPalette get pal => widget.pal;
  bool get _isEdit => widget.existing != null;
  bool get _recMode => widget.recorderWalletId != null;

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
    _amountCtrl = TextEditingController(text: e == null ? '' : _fmt(e.amount));
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    final wanted = e?.categoryId;
    _catId = widget.cats.any((c) => c.id == wanted)
        ? wanted
        : widget.cats.first.id;
    _date = e == null ? DateTime.now() : DateTime.parse(e.date);
    _paySource = e?.paySource;
    _payWalletId = e?.payWalletId;
    // المسجّل: الافتراضي تحميل المصروف الجديد على محفظته
    if (_recMode && e == null) {
      _paySource = PaySource.wallet;
      _payWalletId = widget.recorderWalletId;
    }
    if (widget.showCash || _recMode) _loadWallets();
    if (_isEdit) {
      _loadExistingSource();
    } else {
      _noteCtrl.addListener(_onNoteChanged);
      _loadLastCategory();
    }
  }

  // نقرأ مصدر الدفع من القاعدة عند التعديل: قد يكون تغيّر من شاشة النقدية
  Future<void> _loadExistingSource() async {
    final id = widget.existing?.id;
    if (id == null) return;
    final c = await _walletSvc.getExpenseSource(id);
    if (!mounted || _sourceTouched || c == null) return;
    setState(() {
      _paySource = c.source;
      _payWalletId = c.walletId;
    });
  }

  Future<void> _loadWallets() async {
    final wallets = await _walletSvc.getWallets();
    if (!mounted) return;
    setState(() => _wallets = wallets);
  }

  // اقتراح مصدر الدفع من آخر مصروف في التصنيف نفسه (إلا إن اختار المستخدم بنفسه)
  Future<void> _suggestSource() async {
    final id = _catId;
    if (!widget.showCash || _isEdit || id == null || _sourceTouched) return;
    final c = await _walletSvc.lastSourceForCategory(id);
    if (!mounted || _sourceTouched || _catId != id) return;
    setState(() {
      _paySource = c?.source;
      _payWalletId = c?.walletId;
    });
  }

  // تذكّر آخر تصنيف مستخدم، ثم تحميل المبالغ السريعة والمصدر له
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
    _suggestSource();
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

  @override
  void dispose() {
    _debounce?.cancel();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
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

  void _toggleSource(String source) {
    setState(() {
      _sourceTouched = true;
      if (_paySource == source) {
        _paySource = null;
        _payWalletId = null;
        return;
      }
      _paySource = source;
      if (source == PaySource.wallet) {
        if (!_wallets.any((w) => w.id == _payWalletId)) {
          _payWalletId = _wallets.isEmpty ? null : _wallets.first.id;
        }
      } else {
        _payWalletId = null;
      }
    });
  }

  // المسجّل: اختيار إلزامي بين كاش ومحفظته (لا يمكن تركه فارغاً)
  void _recSelect(String source) {
    setState(() {
      _sourceTouched = true;
      _paySource = source;
      _payWalletId =
          source == PaySource.wallet ? widget.recorderWalletId : null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;

    final amount = _parse(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغ المصروف');
      return;
    }

    String? src = _paySource;
    int? wid = _payWalletId;
    if (_recMode) {
      if (src == PaySource.cash) {
        wid = null;
      } else {
        src = PaySource.wallet;
        wid = widget.recorderWalletId;
      }
    } else if (widget.showCash) {
      if (src == PaySource.wallet && wid == null) {
        setState(() => _error = 'اختر المحفظة التي دُفع منها');
        return;
      }
      if (src != PaySource.wallet) wid = null;
    } else if (!_isEdit) {
      src = null;
      wid = null;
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
        paySource: src,
        payWalletId: wid,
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
          cashWithdrawn: e.cashWithdrawn, // الحقل القديم يبقى كما هو
          paySource: src,
          payWalletId: wid,
        ),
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
            _suggestSource();
          },
        ),
      ),
    );
  }

  // قسم المسجّل: تحميل المصروف على كاش أو على محفظته (يظهر اسمها)
  Widget _recorderSourceSection() {
    final rid = widget.recorderWalletId;
    final matches = _wallets.where((w) => w.id == rid);
    final walletName = matches.isEmpty ? 'محفظتي' : matches.first.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.payments_outlined, color: pal.primaryBlue, size: 20),
            const SizedBox(width: 8),
            Text('تحميل المصروف على',
                style: TextStyle(
                    color: pal.textPrimary, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('كاش'),
              selected: _paySource == PaySource.cash,
              onSelected: (_) => _recSelect(PaySource.cash),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.account_balance_wallet_outlined,
                  size: 16),
              label: Text(walletName),
              selected: _paySource != PaySource.cash,
              onSelected: (_) => _recSelect(PaySource.wallet),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sourceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.payments_outlined, color: pal.primaryBlue, size: 20),
            const SizedBox(width: 8),
            Text('مصدر الدفع',
                style: TextStyle(
                    color: pal.textPrimary, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('كاش'),
              selected: _paySource == PaySource.cash,
              onSelected: (_) => _toggleSource(PaySource.cash),
            ),
            ChoiceChip(
              label: const Text('محفظة'),
              selected: _paySource == PaySource.wallet,
              onSelected: (_) => _toggleSource(PaySource.wallet),
            ),
            ChoiceChip(
              label: const Text('بنك'),
              selected: _paySource == PaySource.bank,
              onSelected: (_) => _toggleSource(PaySource.bank),
            ),
          ],
        ),
        if (_paySource == PaySource.wallet) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            value: _wallets.any((w) => w.id == _payWalletId)
                ? _payWalletId
                : null,
            dropdownColor: pal.cardElevated,
            items: _wallets
                .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                .toList(),
            onChanged: (v) => setState(() {
              _sourceTouched = true;
              _payWalletId = v;
            }),
            decoration: const InputDecoration(
                hintText: 'اختر المحفظة',
                prefixIcon: Icon(Icons.account_balance_wallet_outlined)),
          ),
        ],
        if (_paySource == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('بلا مصدر: يظهر «غير محدد» في شاشة النقدية والمحافظ.',
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
          ),
      ],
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
                _suggestSource();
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
              const SizedBox(height: 16),
              _sourceSection(),
            ] else if (_recMode) ...[
              const SizedBox(height: 16),
              _recorderSourceSection(),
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
