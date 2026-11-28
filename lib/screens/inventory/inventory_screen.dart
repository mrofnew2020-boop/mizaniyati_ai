import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_colors.dart';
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
  final _cashCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  DateTime _day = _today();
  InventoryCalc? _calc;
  List<Inventory> _history = [];
  bool _loading = true;
  bool _saving = false;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cashCtrl.dispose();
    _bankCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool spinner = true}) async {
    if (spinner) setState(() => _loading = true);
    final calc = await _svc.calculate(_day);
    final hist = await _svc.getAll();
    if (!mounted) return;
    setState(() {
      _calc = calc;
      _history = hist;
      _loading = false;
    });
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
      _cashCtrl.text.trim().isNotEmpty || _bankCtrl.text.trim().isNotEmpty;

  double? get _actual {
    if (!_hasInput) return null;
    final c = _num(_cashCtrl);
    final b = _num(_bankCtrl);
    if (c == null || b == null) return null;
    return InventoryService.round2(c + b);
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
    await _load();
  }

  Future<void> _confirmSave() async {
    final calc = _calc;
    final actual = _actual;
    if (calc == null || actual == null) return;
    final diff = InventoryService.round2(actual - calc.expected);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد تسجيل الجرد'),
        content: Column(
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
          ],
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
    final cash = _num(_cashCtrl);
    final bank = _num(_bankCtrl);
    if (cash == null || bank == null) return;
    setState(() => _saving = true);
    try {
      await _svc.save(
        day: _day,
        cash: cash,
        bank: bank,
        reason: _reasonCtrl.text,
      );
      _cashCtrl.clear();
      _bankCtrl.clear();
      _reasonCtrl.clear();
      await _load(spinner: false);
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
            'سيُحذف هذا الجرد، وتتغير بذلك تسويات الجرود التي بعده. هل تريد المتابعة؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف',
                  style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true || inv.id == null) return;
    await _svc.delete(inv.id!);
    await _load(spinner: false);
  }

  void _snack(String msg, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: ok ? AppColors.success : AppColors.danger,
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
      color: AppColors.success,
      rows: list.map((e) {
        final parts = <String>[DateHelper.formatArabic(DateTime.parse(e.date))];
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
      color: AppColors.danger,
      rows: list.map(_expenseRow).toList(),
    );
  }

  Future<void> _showExpenseToday() async {
    final list = await _svc.expensesOn(_day);
    if (!mounted) return;
    _openDetails(
      title: 'منصرف يوم ${DateHelper.formatArabic(_day)}',
      total: _calc?.expenseToday ?? 0,
      color: AppColors.danger,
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
          decoration: const BoxDecoration(
            color: AppColors.card,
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
                          color: AppColors.textMuted,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppColors.textPrimary,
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
                    const Divider(height: 24, color: AppColors.divider),
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('لا توجد عمليات',
                            style: TextStyle(color: AppColors.textSecondary)),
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
                              style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600)),
                          if (r.subtitle.isNotEmpty)
                            Text(r.subtitle,
                                style: const TextStyle(
                                    color: AppColors.textMuted, fontSize: 12)),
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
      ? AppColors.success
      : (d < 0 ? AppColors.danger : AppColors.primaryBlue);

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
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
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
              const Icon(Icons.chevron_left,
                  color: AppColors.textMuted, size: 20),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(t,
            style: const TextStyle(
                color: AppColors.textPrimary,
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
                const SizedBox(height: 12),
                _actualCard(),
                const SizedBox(height: 12),
                _resultCard(_calc!),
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
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: Text('لم تسجّل أي جرد بعد',
                          style: TextStyle(color: AppColors.textSecondary)),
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
            const Icon(Icons.event, color: AppColors.primaryBlue),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('تاريخ الجرد',
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 12)),
                  Text(DateHelper.formatArabic(_day),
                      style: const TextStyle(
                          color: AppColors.textPrimary,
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
              color: AppColors.success,
              onTap: _showIncome,
            ),
            _totalRow(
              label: 'جملة المنصرف قبل يوم الجرد',
              value: c.expenseBefore,
              color: AppColors.danger,
              onTap: _showExpenseBefore,
            ),
            _totalRow(
              label: 'جملة منصرف يوم الجرد',
              value: c.expenseToday,
              color: AppColors.danger,
              onTap: _showExpenseToday,
            ),
            if (c.prevAdjustments != 0)
              _totalRow(
                label: 'تسويات الجرود السابقة',
                value: c.prevAdjustments,
                color: _diffColor(c.prevAdjustments),
              ),
            const Divider(color: AppColors.divider),
            _totalRow(
              label: 'الرصيد المتوقع في يوم الجرد',
              value: c.expected,
              color: AppColors.primaryBlue,
              strong: true,
            ),
          ],
        ),
      );

  Widget _actualCard() {
    final actual = _actual;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الرصيد الفعلي',
              style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _moneyField(_cashCtrl, 'رصيد الكاش', Icons.payments_outlined),
          const SizedBox(height: 10),
          _moneyField(_bankCtrl, 'رصيد البنك', Icons.account_balance_outlined),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text('المجموع الفعلي',
                    style: TextStyle(color: AppColors.textSecondary)),
              ),
              Text(
                actual == null ? '—' : CurrencyFormatter.format(actual),
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moneyField(TextEditingController c, String label, IconData icon) {
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫٬]')),
      ],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        suffixText: 'ج.م',
      ),
    );
  }

  Widget _resultCard(InventoryCalc c) {
    final actual = _actual;
    if (actual == null) {
      return const GlassCard(
        child: Center(
          child: Text('أدخل رصيد الكاش أو البنك لحساب الزيادة أو العجز',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary)),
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
          const Text('نتيجة الجرد',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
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
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
              ),
              Text(CurrencyFormatter.format(v),
                  style: TextStyle(
                      color: c ?? AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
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
          iconColor: AppColors.textSecondary,
          collapsedIconColor: AppColors.textSecondary,
          title: Text(
            'جرد ${DateHelper.formatArabic(DateTime.parse(inv.inventoryDate))}',
            style: const TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700),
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
            line('الكاش', inv.cash),
            line('البنك', inv.bank),
            line('الرصيد الفعلي', inv.actualBalance),
            if (inv.reason != null && inv.reason!.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('السبب: ${inv.reason}',
                      style: const TextStyle(
                          color: AppColors.textPrimary, fontSize: 13)),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => _delete(inv),
                icon: const Icon(Icons.delete_outline,
                    color: AppColors.danger, size: 18),
                label: const Text('حذف',
                    style: TextStyle(color: AppColors.danger)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
