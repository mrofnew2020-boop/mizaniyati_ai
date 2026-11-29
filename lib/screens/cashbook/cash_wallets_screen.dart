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
              'لم تُسجَّل أرصدة المحافظ في هذا اليوم بعد، فالفرق محسوب على آخر أرصدة مرحّلة.',
              style:
                  TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
          ],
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
