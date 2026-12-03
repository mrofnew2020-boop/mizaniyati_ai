import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../models/inventory.dart';
import '../../services/inventory_service.dart';
import '../shared/widgets/gradient_button.dart';

/// صف في نافذة التفاصيل.
class _DetailRow {
  final String title;
  final String subtitle;
  final double amount;
  const _DetailRow(this.title, this.subtitle, this.amount);
}

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _svc = InventoryService();
  final _homeCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final Map<int, TextEditingController> _walletCtrls = {};

  DateTime _day = _today();
  InventoryCalc? _calc;
  List<Inventory> _history = [];
  bool _loading = true;
  bool _saving = false;

  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _homeCtrl.dispose();
    _bankCtrl.dispose();
    _reasonCtrl.dispose();
    for (final c in _walletCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// reset = true: تفريغ الحقول وإعادة تعبئة المحافظ من شاشة النقدية
  /// (عند فتح الشاشة أو تغيير اليوم أو بعد الحفظ).
  Future<void> _load({bool spinner = true, bool reset = false}) async {
    if (spinner) setState(() => _loading = true);
    final calc = await _svc.calculate(_day);
    final hist = await _svc.getAll();
    if (!mounted) return;
    setState(() {
      _calc = calc;
      _history = hist;
      _loading = false;
      if (reset) {
        _resetInputs(calc);
      } else {
        _syncWalletCtrls(calc);
      }
    });
  }

  void _resetInputs(InventoryCalc calc) {
    _homeCtrl.clear();
    _bankCtrl.clear();
    _reasonCtrl.clear();
    final old = _walletCtrls.values.toList();
    _walletCtrls.clear();
    for (final w in calc.split.wallets) {
      final e = w.expected;
      _walletCtrls[w.walletId!] = TextEditingController(
          text: (e == null || e < 0) ? '' : _fmt(e));
    }
    // لا نتخلص من المتحكمات القديمة إلا بعد إعادة بناء الواجهة
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
  }

  void _syncWalletCtrls(InventoryCalc calc) {
    for (final w in calc.split.wallets) {
      _walletCtrls.putIfAbsent(w.walletId!, () => TextEditingController());
    }
  }

  // ---------- قراءة الأرقام ----------

  static double? _parse(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < arabic.length; i++) {
      t = t.replaceAll(arabic[i], '$i');
    }
    t = t.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
    final v = double.tryParse(t);
    if (v == null || v.isNaN || v.isInfinite || v < 0) return null;
    return v;
  }

  /// فارغ = 0، وغير صالح = null.
  double? _num(TextEditingController c) {
    if (c.text.trim().isEmpty) return 0;
    return _parse(c.text);
  }

  bool get _hasInput =>
      _homeCtrl.text.trim().isNotEmpty || _bankCtrl.text.trim().isNotEmpty;

  /// قيم المحافظ الفعلية (null إن كان أحدها غير صالح).
  Map<int, double>? get _walletValues {
    final out = <int, double>{};
    for (final e in _walletCtrls.entries) {
      final v = _num(e.value);
      if (v == null) return null;
      out[e.key] = v;
    }
    return out;
  }

  double? get _actual {
    if (!_hasInput) return null;
    final h = _num(_homeCtrl);
    final b = _num(_bankCtrl);
    final w = _walletValues;
    if (h == null || b == null || w == null) return null;
    return InventoryService.round2(
        h + w.values.fold(0.0, (s, v) => s + v) + b);
  }

  SplitDiffs? get _splitDiffs {
    final calc = _calc;
    if (calc == null || _actual == null) return null;
    return calc.split.diffs(
      home: _num(_homeCtrl)!,
      walletActuals: _walletValues!,
      bank: _num(_bankCtrl)!,
    );
  }

  // ---------- الإجراءات ----------

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: _today(),
    );
    if (picked == null) return;
    _day = DateTime(picked.year, picked.month, picked.day);
    await _load(reset: true);
  }

  Future<void> _confirmSave() async {
    final calc = _calc;
    final actual = _actual;
    if (calc == null || actual == null) return;
    final diff = InventoryService.round2(actual - calc.expected);
    final sd = _splitDiffs;

    Widget splitLine(String label, double? v) => Text(
          '$label: ${v == null ? 'لا نقطة بداية (يصير هذا الجرد بدايتها)' : _diffLabel(v)}',
          style: TextStyle(
              color: v == null ? pal.textMuted : _diffColor(v), fontSize: 13),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد تسجيل الجرد'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('التاريخ: ${DateHelper.formatArabic(_day)}'),
              const SizedBox(height: 6),
              Text('الرصيد المتوقع: ${CurrencyFormatter.format(calc.expected)}'),
              Text('الرصيد الفعلي: ${CurrencyFormatter.format(actual)}'),
              const SizedBox(height: 6),
              Text(
                _diffLabel(diff),
                style: TextStyle(
                    color: _diffColor(diff), fontWeight: FontWeight.w800),
              ),
              if (sd != null) ...[
                const Divider(height: 20),
                splitLine('كاش المنزل', sd.home),
                splitLine('المحافظ', sd.wallets),
                splitLine('البنك', sd.bank),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تسجيل')),
        ],
      ),
    );
    if (ok == true) await _save();
  }

  Future<void> _save() async {
    final home = _num(_homeCtrl);
    final bank = _num(_bankCtrl);
    final wallets = _walletValues;
    if (home == null || bank == null || wallets == null) return;
    setState(() => _saving = true);
    try {
      await _svc.save(
        day: _day,
        homeCash: home,
        walletActuals: wallets,
        bank: bank,
        reason: _reasonCtrl.text,
      );
      await _load(spinner: false, reset: true);
      _snack('تم تسجيل الجرد ✅');
    } catch (_) {
      _snack('تعذّر تسجيل الجرد', ok: false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(Inventory inv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الجرد'),
        content: const Text(
            'سيُحذف هذا الجرد مع نقاط البداية التي أنشأها، وتتغير بذلك تسويات الجرود التي بعده. هل تريد المتابعة؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('حذف',
                  style: TextStyle(color: pal.danger))),
        ],
      ),
    );
    if (ok != true || inv.id == null) return;
    await _svc.delete(inv.id!);
    await _load(spinner: false, reset: true);
  }

  void _snack(String msg, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: ok ? pal.success : pal.danger,
    ));
  }
    // ---------- نوافذ التفاصيل ----------

  _DetailRow _expenseRow(Expense e) {
    final parts = <String>[DateHelper.formatArabic(DateTime.parse(e.date))];
    if (e.memberName != null && e.memberName!.isNotEmpty) {
      parts.add(e.memberName!);
    }
    if (e.note != null && e.note!.isNotEmpty) parts.add(e.note!);
    return _DetailRow(e.categoryNameSnapshot, parts.join(' · '), e.amount);
  }

  Future<void> _showIncome() async {
    final list = await _svc.incomeUntil(_day);
    if (!mounted) return;
    _openDetails(
      title: 'الدخل حتى ${DateHelper.formatArabic(_day)}',
      total: _calc?.incomeTotal ?? 0,
      color: pal.success,
      rows: list.map((e) {
        final parts = <String>[DateHelper.formatArabic(DateTime.parse(e.date))];
        parts.add(e.dest == 'cash' ? 'إلى الكاش' : 'إلى البنك');
        if (e.note != null && e.note!.isNotEmpty) parts.add(e.note!);
        return _DetailRow(e.sourceNameSnapshot, parts.join(' · '), e.amount);
      }).toList(),
    );
  }

  Future<void> _showExpenseBefore() async {
    final list = await _svc.expensesBefore(_day);
    if (!mounted) return;
    _openDetails(
      title: 'المنصرف قبل ${DateHelper.formatArabic(_day)}',
      total: _calc?.expenseBefore ?? 0,
      color: pal.danger,
      rows: list.map(_expenseRow).toList(),
    );
  }

  Future<void> _showExpenseToday() async {
    final list = await _svc.expensesOn(_day);
    if (!mounted) return;
    _openDetails(
      title: 'منصرف يوم ${DateHelper.formatArabic(_day)}',
      total: _calc?.expenseToday ?? 0,
      color: pal.danger,
      rows: list.map(_expenseRow).toList(),
    );
  }

  void _openDetails({
    required String title,
    required double total,
    required Color color,
    required List<_DetailRow> rows,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, scroll) => Container(
          decoration: BoxDecoration(
            color: pal.card,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            itemCount: rows.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return Column(
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: pal.textMuted,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      'الإجمالي: ${CurrencyFormatter.format(total)}  ·  العدد: ${rows.length}',
                      style: TextStyle(
                          color: color,
                          fontSize: 14,
                          fontWeight: FontWeight.w700),
                    ),
                    Divider(height: 24, color: pal.divider),
                    if (rows.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('لا توجد عمليات',
                            style: TextStyle(color: pal.textSecondary)),
                      ),
                  ],
                );
              }
              final r = rows[i - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.title,
                              style: TextStyle(
                                  color: pal.textPrimary,
                                  fontWeight: FontWeight.w600)),
                          if (r.subtitle.isNotEmpty)
                            Text(r.subtitle,
                                style: TextStyle(
                                    color: pal.textMuted, fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(CurrencyFormatter.format(r.amount),
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ---------- مساعدات العرض ----------

  Color _diffColor(double d) => d > 0
      ? pal.success
      : (d < 0 ? pal.danger : pal.primaryBlue);

  String _diffLabel(double d) {
    if (d > 0) return 'زيادة: ${CurrencyFormatter.format(d)}';
    if (d < 0) return 'عجز: ${CurrencyFormatter.format(d.abs())}';
    return 'مطابق: لا زيادة ولا عجز';
  }

  String _time(DateTime d) {
    final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final suffix = d.hour < 12 ? 'ص' : 'م';
    return '$h12:${d.minute.toString().padLeft(2, '0')} $suffix';
  }

  Widget _totalRow({
    required String label,
    required double value,
    required Color color,
    VoidCallback? onTap,
    bool strong = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: strong
                          ? pal.textPrimary
                          : pal.textSecondary,
                      fontSize: strong ? 15 : 14,
                      fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
            ),
            Text(CurrencyFormatter.format(value),
                style: TextStyle(
                    color: color,
                    fontSize: strong ? 20 : 16,
                    fontWeight: FontWeight.w800)),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_left,
                  color: pal.textMuted, size: 20),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(t,
            style: TextStyle(
                color: pal.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700)),
      );

  // ---------- الواجهة ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الجرد'),
        actions: [
          IconButton(
            tooltip: 'تحديث الأرقام',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(spinner: false),
          ),
        ],
      ),
      body: _loading || _calc == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _dateCard(),
                const SizedBox(height: 12),
                _totalsCard(_calc!),
                if (_calc!.split.unspecifiedCount > 0) ...[
                  const SizedBox(height: 12),
                  _unspecifiedCard(_calc!.split),
                ],
                const SizedBox(height: 12),
                _actualCard(),
                const SizedBox(height: 12),
                _resultCard(_calc!),
                const SizedBox(height: 12),
                _splitCard(),
                const SizedBox(height: 16),
                GradientButton(
                  label: 'تسجيل الجرد',
                  icon: Icons.fact_check_outlined,
                  loading: _saving,
                  onPressed: (_actual == null || _saving) ? null : _confirmSave,
                ),
                const SizedBox(height: 24),
                _sectionTitle('الجرود السابقة'),
                if (_history.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: Text('لم تسجّل أي جرد بعد',
                          style: TextStyle(color: pal.textSecondary)),
                    ),
                  )
                else
                  ..._history.map(_historyTile),
              ],
            ),
    );
  }

  Widget _dateCard() => GlassCard(
        child: Row(
          children: [
            Icon(Icons.event, color: pal.primaryBlue),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('تاريخ الجرد',
                      style: TextStyle(
                          color: pal.textSecondary, fontSize: 12)),
                  Text(DateHelper.formatArabic(_day),
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            TextButton(onPressed: _pickDate, child: const Text('تغيير')),
          ],
        ),
      );

  Widget _totalsCard(InventoryCalc c) => GlassCard(
        child: Column(
          children: [
            _totalRow(
              label: 'جملة الدخل (حتى يوم الجرد)',
              value: c.incomeTotal,
              color: pal.success,
              onTap: _showIncome,
            ),
            _totalRow(
              label: 'جملة المنصرف قبل يوم الجرد',
              value: c.expenseBefore,
              color: pal.danger,
              onTap: _showExpenseBefore,
            ),
            _totalRow(
              label: 'جملة منصرف يوم الجرد',
              value: c.expenseToday,
              color: pal.danger,
              onTap: _showExpenseToday,
            ),
            if (c.prevAdjustments != 0)
              _totalRow(
                label: 'تسويات الجرود السابقة',
                value: c.prevAdjustments,
                color: _diffColor(c.prevAdjustments),
              ),
            Divider(color: pal.divider),
            _totalRow(
              label: 'الرصيد المتوقع في يوم الجرد',
              value: c.expected,
              color: pal.primaryBlue,
              strong: true,
            ),
          ],
        ),
      );

  Widget _unspecifiedCard(SplitCalc sp) => GlassCard(
        tint: pal.warning,
        borderColor: pal.warning.withOpacity(0.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'تنبيه: ${sp.unspecifiedCount} مصروف بلا مصدر دفع '
              '(${CurrencyFormatter.format(sp.unspecifiedTotal)})',
              style: TextStyle(
                  color: pal.warning,
                  fontSize: 14,
                  fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'هذه المصروفات تدخل في الفرق الكلي ولا تدخل في فروق الكاش والمحافظ والبنك. '
              'حدّد مصدرها من شاشة «النقدية والمحافظ» قبل الحفظ لتكون الفروق أدق.',
              style:
                  TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      );
    Widget _actualCard() {
    final actual = _actual;
    final sp = _calc!.split;
    String hint(double? expected) => expected == null
        ? 'لا نقطة بداية بعد'
        : 'المتوقع: ${CurrencyFormatter.format(expected)}';
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('الرصيد الفعلي',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _moneyField(_homeCtrl, 'رصيد كاش المنزل', Icons.home_outlined,
              hint: hint(sp.expectedHome)),
          const SizedBox(height: 14),
          Text(
            'المحافظ: المبلغ معبّأ من شاشة النقدية، عدّله إن كان الفعلي مختلفاً.',
            style: TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 8),
          for (final w in sp.wallets) ...[
            _moneyField(
              _walletCtrls.putIfAbsent(
                  w.walletId!, () => TextEditingController()),
              w.title,
              Icons.account_balance_wallet_outlined,
              hint: hint(w.expected),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          _moneyField(_bankCtrl, 'رصيد البنك', Icons.account_balance_outlined,
              hint: hint(sp.expectedBank)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text('المجموع الفعلي (كاش المنزل + المحافظ + البنك)',
                    style: TextStyle(color: pal.textSecondary)),
              ),
              Text(
                actual == null ? '—' : CurrencyFormatter.format(actual),
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moneyField(TextEditingController c, String label, IconData icon,
      {String? hint}) {
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫٬]')),
      ],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        suffixText: 'ج.م',
      ),
    );
  }

  Widget _resultCard(InventoryCalc c) {
    final actual = _actual;
    if (actual == null) {
      return GlassCard(
        child: Center(
          child: Text('أدخل رصيد كاش المنزل أو البنك لحساب الزيادة أو العجز',
              textAlign: TextAlign.center,
              style: TextStyle(color: pal.textSecondary)),
        ),
      );
    }
    final diff = InventoryService.round2(actual - c.expected);
    final color = _diffColor(diff);
    return GlassCard(
      tint: color,
      borderColor: color.withOpacity(0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('نتيجة الجرد (الفرق الكلي)',
              style: TextStyle(color: pal.textSecondary, fontSize: 12)),
          const SizedBox(height: 4),
          Text(_diffLabel(diff),
              style: TextStyle(
                  color: color, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: diff == 0
                  ? 'ملاحظة (اختياري)'
                  : 'سبب ${diff > 0 ? 'الزيادة' : 'العجز'} (اختياري)',
              prefixIcon: const Icon(Icons.notes),
            ),
          ),
        ],
      ),
    );
  }

  /// الفروق الثلاثة: كاش المنزل، المحافظ، البنك
  Widget _splitCard() {
    final d = _splitDiffs;
    if (d == null) return const SizedBox.shrink();

    Widget row(String label, double? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: pal.textSecondary,
                        fontWeight: FontWeight.w600)),
              ),
              Text(
                v == null ? 'لا نقطة بداية' : _diffLabel(v),
                style: TextStyle(
                    color: v == null ? pal.textMuted : _diffColor(v),
                    fontWeight: FontWeight.w700,
                    fontSize: 13),
              ),
            ],
          ),
        );

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('تفصيل الفروق',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          row('كاش المنزل', d.home),
          row('المحافظ', d.wallets),
          row('البنك', d.bank),
          const SizedBox(height: 6),
          Text(
            'الحساب الذي يظهر «لا نقطة بداية» يصير هذا الجرد بدايته، ويظهر فرقه من الجرد التالي. '
            'وعند الحفظ تصير أرصدتك الفعلية نقاط بداية جديدة للحسابات الثلاثة.',
            style: TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _historyTile(Inventory inv) {
    final color = _diffColor(inv.difference);
    final saved = DateTime.tryParse(inv.createdAt)?.toLocal();
    final savedText = saved == null
        ? ''
        : 'سُجّل ${DateHelper.formatArabic(saved)} · ${_time(saved)}';

    Widget line(String label, double v, {Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: pal.textSecondary, fontSize: 13)),
              ),
              Text(CurrencyFormatter.format(v),
                  style: TextStyle(
                      color: c ?? pal.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
            ],
          ),
        );

    Widget diffLine(String label, double? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: pal.textSecondary, fontSize: 13)),
              ),
              Text(
                v == null ? 'لا نقطة بداية' : _diffLabel(v),
                style: TextStyle(
                    color: v == null ? pal.textMuted : _diffColor(v),
                    fontWeight: FontWeight.w600,
                    fontSize: 13),
              ),
            ],
          ),
        );

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          iconColor: pal.textSecondary,
          collapsedIconColor: pal.textSecondary,
          title: Text(
            'جرد ${DateHelper.formatArabic(DateTime.parse(inv.inventoryDate))}',
            style: TextStyle(
                color: pal.textPrimary, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            '${_diffLabel(inv.difference)}${savedText.isEmpty ? '' : '\n$savedText'}',
            style: TextStyle(color: color, fontSize: 12),
          ),
          children: [
            line('الدخل', inv.incomeTotal),
            line('المنصرف قبل الجرد', inv.expenseBefore),
            line('منصرف يوم الجرد', inv.expenseToday),
            if (inv.prevAdjustments != 0)
              line('تسويات سابقة', inv.prevAdjustments),
            line('الرصيد المتوقع', inv.expectedBalance),
            if (inv.hasSplit) ...[
              line('كاش المنزل', inv.homeCash ?? 0),
              line('المحافظ', inv.walletsTotal ?? 0),
            ] else
              line('الكاش', inv.cash),
            line('البنك', inv.bank),
            line('الرصيد الفعلي', inv.actualBalance),
            if (inv.hasSplit) ...[
              Divider(color: pal.hairline),
              diffLine('فرق كاش المنزل', inv.homeDiff),
              diffLine('فرق المحافظ', inv.walletsDiff),
              diffLine('فرق البنك', inv.bankDiff),
            ],
            if (inv.reason != null && inv.reason!.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('السبب: ${inv.reason}',
                      style: TextStyle(
                          color: pal.textPrimary, fontSize: 13)),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => _delete(inv),
                icon: Icon(Icons.delete_outline,
                    color: pal.danger, size: 18),
                label: Text('حذف',
                    style: TextStyle(color: pal.danger)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
