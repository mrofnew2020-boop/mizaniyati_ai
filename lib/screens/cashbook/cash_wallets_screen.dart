import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../models/wallet.dart';
import '../../services/wallet_service.dart';

class CashWalletsScreen extends StatefulWidget {
  const CashWalletsScreen({super.key});

  @override
  State<CashWalletsScreen> createState() => _CashWalletsScreenState();
}

class _CashWalletsScreenState extends State<CashWalletsScreen> {
  final _svc = WalletService();
  DateTime _day = _today();
  WalletDaySummary? _summary;
  bool _loading = true;

  AppPalette get pal => context.palette;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool get _isToday => _day == _today();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool spinner = true}) async {
    if (spinner) setState(() => _loading = true);
    final s = await _svc.daySummary(_day);
    if (!mounted) return;
    setState(() {
      _summary = s;
      _loading = false;
    });
  }

  void _shift(int days) {
    setState(() => _day = DateTime(_day.year, _day.month, _day.day + days));
    _load();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
    _load();
  }

  Future<void> _rename(Wallet w) async {
    final ctrl = TextEditingController(text: w.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('اسم المحفظة', style: TextStyle(color: pal.textPrimary)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'اسم المحفظة'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    final name = ctrl.text.trim();
    if (ok == true && name.isNotEmpty && w.id != null) {
      await _svc.renameWallet(w.id!, name);
      if (mounted) _load(spinner: false);
    }
  }

  Future<void> _recordBalances(WalletDaySummary s) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _BalancesSheet(
        pal: pal,
        day: _day,
        wallets: s.wallets,
        svc: _svc,
      ),
    );
    if (saved == true && mounted) _load(spinner: false);
  }

  Future<void> _deleteEntry(WalletBalanceEntry e) async {
    await _svc.deleteBalanceEntry(e.id);
    if (mounted) _load(spinner: false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('النقدية والمحافظ'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(spinner: false),
          ),
        ],
      ),
      body: (_loading || s == null)
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _load(spinner: false),
              color: pal.primaryBlue,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  _dateBar(),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _recordBalances(s),
                      icon: const Icon(Icons.edit_note),
                      label: const Text('تسجيل أرصدة المحافظ'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _stat('المسحوب من النقدية', s.withdrawn, pal.primaryBlue,
                          Icons.payments_outlined),
                      const SizedBox(width: 10),
                      _stat('المنصرف', s.spent, pal.primaryPink,
                          Icons.arrow_upward),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _walletsCard(s),
                  const SizedBox(height: 12),
                  _reconCard(s),
                  if (s.balanceEntries.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _manualCard(s),
                  ],
                  const SizedBox(height: 20),
                  Text('عمليات اليوم (${s.expenses.length})',
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (s.expenses.isEmpty)
                    _empty('لا توجد عمليات مسجلة في هذا اليوم')
                  else
                    ...s.expenses.map((e) => _opTile(e, s)),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  Widget _dateBar() {
    return GlassCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'اليوم السابق',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _shift(-1),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _pickDay,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Text(DateHelper.formatArabic(_day),
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700)),
                    Text(_isToday ? 'اليوم' : 'اضغط لاختيار يوم آخر',
                        style: TextStyle(color: pal.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'اليوم التالي',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _shift(1),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, double v, Color color, IconData icon) {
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
                Flexible(
                  child: Text(label,
                      style:
                          TextStyle(color: pal.textSecondary, fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(CurrencyFormatter.format(v),
                style: TextStyle(
                    color: color, fontSize: 17, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Widget _walletsCard(WalletDaySummary s) {
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('باقي كل محفظة',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final e in s.wallets)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.account_balance_wallet_outlined,
                      size: 18, color: pal.primaryBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(e.wallet.name,
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontWeight: FontWeight.w600)),
                  ),
                  if (!e.hasRecord)
                    _tag('بلا رصيد', pal.textMuted)
                  else if (e.carried)
                    _tag('مرحّل', pal.warning),
                  const SizedBox(width: 8),
                  Text(CurrencyFormatter.format(e.closing),
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontWeight: FontWeight.w700)),
                  IconButton(
                    tooltip: 'تغيير الاسم',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.edit_outlined,
                        size: 18, color: pal.textMuted),
                    onPressed: () => _rename(e.wallet),
                  ),
                ],
              ),
            ),
          Divider(color: pal.hairline),
          Row(
            children: [
              Expanded(
                child: Text('جملة المتبقي بالمحافظ',
                    style: TextStyle(
                        color: pal.textPrimary,
                        fontWeight: FontWeight.w800)),
              ),
              Text(CurrencyFormatter.format(s.closingTotal),
                  style: TextStyle(
                      color: pal.primaryBlue,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reconCard(WalletDaySummary s) {
    final diff = s.difference;
    final ok = diff.abs() < 0.005;
    final Color color = ok ? pal.success : (diff > 0 ? pal.danger : pal.warning);
    final String verdict = ok
        ? 'متطابق، لا يوجد فرق'
        : diff > 0
            ? 'ناقص ${CurrencyFormatter.format(diff)}: منصرف غير مسجَّل أو مبلغ مفقود'
            : 'زائد ${CurrencyFormatter.format(-diff)}: مبلغ باقٍ لم يُسجَّل سحبه أو مصدره';
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('مطابقة اليوم',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _line('باقي أمس بالمحافظ', s.openingTotal),
          _line('+ مسحوب اليوم', s.withdrawn),
          _line('− منصرف اليوم', s.spent),
          Divider(color: pal.hairline),
          _line('المتوقع بالمحافظ', s.expectedTotal, bold: true),
          _line('المتبقي المسجَّل فعلاً', s.closingTotal, bold: true),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.4)),
            ),
            child: Text(verdict,
                style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.4)),
          ),
          if (!s.anyRecordedToday && (s.withdrawn > 0 || s.spent > 0)) ...[
            const SizedBox(height: 8),
            Text(
              'لم تُسجَّل أرصدة المحافظ في هذا اليوم بعد، فالفرق محسوب على آخر أرصدة مرحّلة. '
              'سجّلها بزر «تسجيل أرصدة المحافظ» أو من خانة الباقي في المصروف.',
              style:
                  TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _manualCard(WalletDaySummary s) {
    final names = {for (final w in s.wallets) w.wallet.id!: w.wallet.name};
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('أرصدة مسجَّلة يدوياً',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final e in s.balanceEntries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(names[e.walletId] ?? 'محفظة',
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontWeight: FontWeight.w600)),
                  ),
                  _tag(e.isOpening ? 'بداية اليوم' : 'نهاية اليوم',
                      e.isOpening ? pal.primaryBlue : pal.success),
                  const SizedBox(width: 8),
                  Text(CurrencyFormatter.format(e.balance),
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontWeight: FontWeight.w700)),
                  IconButton(
                    tooltip: 'حذف',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: pal.danger),
                    onPressed: () => _deleteEntry(e),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(String label, double v, {bool bold = false}) {
    final w = bold ? FontWeight.w800 : FontWeight.w500;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    color: bold ? pal.textPrimary : pal.textSecondary,
                    fontWeight: w)),
          ),
          Text(CurrencyFormatter.format(v),
              style: TextStyle(color: pal.textPrimary, fontWeight: w)),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }

  Widget _opTile(Expense e, WalletDaySummary s) {
    final names = {for (final w in s.wallets) w.wallet.id!: w.wallet.name};
    final balances = s.balancesByExpense[e.id] ?? const <int, double>{};
    final cash = e.cashWithdrawn;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 8),
      radius: 14,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.categoryNameSnapshot,
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                    if (e.note != null && e.note!.isNotEmpty)
                      Text(e.note!,
                          style: TextStyle(
                              color: pal.primaryBlue, fontSize: 11)),
                  ],
                ),
              ),
              Text(CurrencyFormatter.format(e.amount),
                  style: TextStyle(
                      color: pal.primaryPink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          if ((cash != null && cash > 0) || balances.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (cash != null && cash > 0)
                  _tag('سحب نقدي: ${CurrencyFormatter.format(cash)}',
                      pal.primaryBlue),
                for (final entry in balances.entries)
                  _tag(
                      '${names[entry.key] ?? 'محفظة'}: ${CurrencyFormatter.format(entry.value)}',
                      pal.success),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _empty(String msg) => GlassCard(
        width: double.infinity,
        radius: 16,
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.inbox_outlined, color: pal.textMuted, size: 42),
            const SizedBox(height: 8),
            Text(msg,
                style: TextStyle(color: pal.textSecondary, fontSize: 13)),
          ],
        ),
      );
}

/// نافذة تسجيل أرصدة المحافظ يدوياً (بدون مصروف).
class _BalancesSheet extends StatefulWidget {
  final AppPalette pal;
  final DateTime day;
  final List<WalletDayEntry> wallets;
  final WalletService svc;

  const _BalancesSheet({
    required this.pal,
    required this.day,
    required this.wallets,
    required this.svc,
  });

  @override
  State<_BalancesSheet> createState() => _BalancesSheetState();
}

class _BalancesSheetState extends State<_BalancesSheet> {
  final Map<int, TextEditingController> _ctrls = {};
  bool _opening = false;
  bool _saving = false;
  String? _error;

  AppPalette get pal => widget.pal;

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
    for (final w in widget.wallets) {
      _ctrls[w.wallet.id!] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final balances = <int, double>{};
    for (final w in widget.wallets) {
      final t = _ctrls[w.wallet.id!]?.text.trim() ?? '';
      if (t.isEmpty) continue;
      final v = _parse(t);
      if (v == null || v < 0) {
        setState(() => _error = 'رصيد ${w.wallet.name} غير صالح');
        return;
      }
      balances[w.wallet.id!] = v;
    }
    if (balances.isEmpty) {
      setState(() => _error = 'اكتب رصيد محفظة واحدة على الأقل');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.svc.saveBalanceEntries(
      day: widget.day,
      isOpening: _opening,
      balances: balances,
    );
    if (!mounted) return;
    Navigator.pop(context, true);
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
            Text('تسجيل أرصدة المحافظ',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(DateHelper.formatArabic(widget.day),
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('الآن / نهاية اليوم'),
                  selected: !_opening,
                  onSelected: (_) => setState(() => _opening = false),
                ),
                ChoiceChip(
                  label: const Text('بداية اليوم'),
                  selected: _opening,
                  onSelected: (_) => setState(() => _opening = true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _opening
                  ? 'رصيد بداية اليوم يُحسب كباقي أمس، ويدخل في مطابقة هذا اليوم.'
                  : 'اكتب الرصيد الفعلي الموجود في كل محفظة الآن. اترك المحفظة فارغة إن لم تريد تسجيلها.',
              style: TextStyle(
                  color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 12),
            for (final w in widget.wallets) ...[
              TextField(
                controller: _ctrls[w.wallet.id!],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: w.wallet.name,
                  hintText: w.hasRecord
                      ? 'المسجَّل حالياً: ${CurrencyFormatter.format(w.closing)}'
                      : 'بلا رصيد مسجَّل',
                  prefixIcon:
                      const Icon(Icons.account_balance_wallet_outlined),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(_error!,
                  style: TextStyle(
                      color: pal.danger,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                child: const Text('حفظ الأرصدة'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
