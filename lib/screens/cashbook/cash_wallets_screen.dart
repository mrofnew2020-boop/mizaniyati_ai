import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../models/wallet.dart';
import '../../services/wallet_service.dart';

// يقبل الأرقام العربية والفاصلة العشرية العربية
double? _parseAmount(String s) {
  var t = s.trim();
  if (t.isEmpty) return null;
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < arabic.length; i++) {
    t = t.replaceAll(arabic[i], '$i');
  }
  t = t.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
  return double.tryParse(t);
}

String _fmtNum(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class CashWalletsScreen extends StatefulWidget {
  const CashWalletsScreen({super.key});

  @override
  State<CashWalletsScreen> createState() => _CashWalletsScreenState();
}

class _CashWalletsScreenState extends State<CashWalletsScreen> {
  final _svc = WalletService();
  DateTime _day = _today();
  CashDaySummary? _summary;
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

  void _snack(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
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

  Future<void> _editOpening(AccountDay a) async {
    final yesterday = DateTime(_day.year, _day.month, _day.day - 1);
    final ctrl =
        TextEditingController(text: a.hasBase ? _fmtNum(a.opening) : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('الرصيد السابق: ${a.title}',
            style: TextStyle(color: pal.textPrimary, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'اكتب المبلغ الذي كان في ${a.title} في نهاية '
              '${DateHelper.formatArabic(yesterday)}. يصير هذا الرقم نقطة البداية '
              'وتُحسب منه الأيام التالية تلقائياً.',
              style:
                  TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: 'المبلغ'),
            ),
          ],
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
    if (ok != true) return;
    final v = _parseAmount(ctrl.text);
    if (v == null || v < 0) {
      _snack('المبلغ غير صالح');
      return;
    }
    await _svc.setOpeningBalance(
        day: _day, kind: a.kind, walletId: a.wallet?.id, balance: v);
    if (mounted) _load(spinner: false);
  }

  /// direction: 0 كاش ← محفظة، 1 محفظة ← كاش، 2 بنك ← كاش
  Future<void> _transfer(int direction, {int? walletId}) async {
    final s = _summary;
    if (s == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _TransferSheet(
        pal: pal,
        day: _day,
        wallets: s.wallets.map((a) => a.wallet!).toList(),
        direction: direction,
        walletId: walletId,
        svc: _svc,
      ),
    );
    if (saved == true && mounted) _load(spinner: false);
  }

  /// بعد أي تعديل أو حذف: تحديث الشاشة ثم تنبيه إن صار أي رصيد بالسالب.
  Future<void> _afterChange() async {
    await _load(spinner: false);
    if (!mounted) return;
    final s = _summary;
    if (s == null) return;
    final neg = <String>[
      if (s.cash.negative) s.cash.title,
      for (final w in s.wallets)
        if (w.negative) w.title,
    ];
    if (neg.isNotEmpty) {
      _snack('تنبيه: رصيد ${neg.join('، ')} بالسالب. راجع الأرصدة أو المصروفات.');
    }
  }

  String _transferDesc(CashTransfer t, CashDaySummary s) =>
      'من ${_accName(t.fromKind, t.fromWalletId, s)} '
      'إلى ${_accName(t.toKind, t.toWalletId, s)}';

  Future<void> _editTransfer(CashTransfer t) async {
    final s = _summary;
    if (s == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _TransferSheet(
        pal: pal,
        day: _day,
        wallets: s.wallets.map((a) => a.wallet!).toList(),
        direction: 0,
        walletId: null,
        svc: _svc,
        existing: t,
        isToday: _isToday,
        lockedLabel: _transferDesc(t, s),
      ),
    );
    if (saved == true && mounted) await _afterChange();
  }

  Future<void> _deleteTransfer(CashTransfer t) async {
    final s = _summary;
    final desc = s == null ? '' : '${_transferDesc(t, s)}\n';
    final pastNote = _isToday
        ? ''
        : '\n\nتنبيه: هذا ليس يوم اليوم، والحذف يغيّر أرصدة الأيام التالية.';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('حذف التحويل؟', style: TextStyle(color: pal.textPrimary)),
        content: Text(
          '$desc'
          'المبلغ: ${CurrencyFormatter.format(t.amount)}\n\n'
          'ستُعاد أرصدة الحسابات المرتبطة به تلقائياً، وقد يصير رصيدها '
          'بالسالب إن كان قد صُرف منها.$pastNote',
          style: TextStyle(color: pal.textSecondary, fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('حذف', style: TextStyle(color: pal.danger))),
        ],
      ),
    );
    if (ok != true) return;
    await _svc.deleteTransfer(t.id);
    if (mounted) await _afterChange();
  }

  Future<int?> _pickWallet() {
    return showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: pal.cardElevated,
        title: Text('اختر المحفظة', style: TextStyle(color: pal.textPrimary)),
        children: [
          for (final a in _summary!.wallets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, a.wallet!.id),
              child: Text(a.title,
                  style: TextStyle(color: pal.textPrimary, fontSize: 15)),
            ),
        ],
      ),
    );
  }

  Future<void> _setSource(Expense e, String source) async {
    if (e.id == null) return;
    int? wid;
    if (source == PaySource.wallet) {
      wid = await _pickWallet();
      if (wid == null) return;
    }
    await _svc.setExpenseSource(e.id!, source, wid);
    if (mounted) _load(spinner: false);
  }

  Future<void> _allToBank() async {
    final n = await _svc.allUnspecifiedToBank(_day);
    if (!mounted) return;
    _snack('تم تحديد $n مصروف كمدفوع من البنك');
    _load(spinner: false);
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
                  _topCard(s),
                  const SizedBox(height: 12),
                  _accountCard(s.cash, s),
                  for (final w in s.wallets) ...[
                    const SizedBox(height: 12),
                    _accountCard(w, s),
                  ],
                  const SizedBox(height: 12),
                  _walletsTotalCard(s),
                  if (s.transfers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _transfersCard(s),
                  ],
                  const SizedBox(height: 20),
                  Text('مصروفات اليوم (${s.expenses.length})',
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (s.expenses.isEmpty)
                    _empty('لا توجد مصروفات مسجلة في هذا اليوم')
                  else
                    ...s.expenses.map((e) => _expenseTile(e, s)),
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

  Widget _miniStat(String label, double v, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(color: pal.textSecondary, fontSize: 12)),
            const SizedBox(height: 4),
            Text(CurrencyFormatter.format(v),
                style: TextStyle(
                    color: color, fontSize: 14, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Widget _topCard(CashDaySummary s) {
    final un = s.unspecified;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('مصروفات اليوم حسب مصدر الدفع',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            children: [
              _miniStat('كاش', s.spentCash, pal.primaryBlue),
              const SizedBox(width: 8),
              _miniStat('محافظ', s.spentWallets, pal.success),
              const SizedBox(width: 8),
              _miniStat('بنك', s.spentBank, pal.primaryPink),
            ],
          ),
          if (un.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.warning.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.warning.withOpacity(0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${un.length} مصروف بلا مصدر دفع '
                    '(${CurrencyFormatter.format(s.unspecifiedTotal)})',
                    style: TextStyle(
                        color: pal.warning,
                        fontSize: 13,
                        fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'حدّد مصدر كل مصروف من القائمة أسفل الشاشة، '
                    'أو اضغط الزر إن كان الباقي كلّه من البنك.',
                    style: TextStyle(
                        color: pal.textMuted, fontSize: 12, height: 1.4),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: _allToBank,
                      child: const Text('الباقي كلّه بنك'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (s.legacyWithdrawn > 0) ...[
            const SizedBox(height: 10),
            Text(
              'مسحوب مسجَّل بالطريقة القديمة في هذا اليوم: '
              '${CurrencyFormatter.format(s.legacyWithdrawn)} '
              '(للعلم فقط، لا يدخل في الحساب)',
              style:
                  TextStyle(color: pal.textMuted, fontSize: 12, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _accountCard(AccountDay a, CashDaySummary s) {
    final isCash = a.kind == AccountKind.cash;
    final color = isCash ? pal.primaryBlue : pal.success;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                  isCash
                      ? Icons.home_outlined
                      : Icons.account_balance_wallet_outlined,
                  size: 20,
                  color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(a.title,
                    style: TextStyle(
                        color: pal.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              if (!isCash)
                IconButton(
                  tooltip: 'تغيير الاسم',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined,
                      size: 18, color: pal.textMuted),
                  onPressed: () => _rename(a.wallet!),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // الرصيد السابق مع زر الضبط
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text('الرصيد السابق',
                        style: TextStyle(
                            color: pal.textSecondary,
                            fontWeight: FontWeight.w500)),
                    const SizedBox(width: 6),
                    if (!a.hasBase) _tag('غير مُدخل', pal.warning),
                  ],
                ),
              ),
              Text(CurrencyFormatter.format(a.opening),
                  style: TextStyle(
                      color: pal.textPrimary, fontWeight: FontWeight.w500)),
              IconButton(
                tooltip: a.hasBase ? 'تعديل الرصيد السابق' : 'أدخل الرصيد السابق',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.edit_note, size: 20, color: pal.primaryBlue),
                onPressed: () => _editOpening(a),
              ),
            ],
          ),
          _line(isCash ? '+ وارد (من المحافظ / البنك)' : '+ وارد من الكاش',
              a.transfersIn),
          _line(isCash ? '− محوَّل إلى المحافظ' : '− أُعيد للكاش',
              a.transfersOut),
          _line('− مصروفات اليوم (${a.expenses.length})', a.spent),
          Divider(color: pal.hairline),
          Row(
            children: [
              Expanded(
                child: Text('الباقي',
                    style: TextStyle(
                        color: pal.textPrimary, fontWeight: FontWeight.w800)),
              ),
              Text(CurrencyFormatter.format(a.closing),
                  style: TextStyle(
                      color: a.negative ? pal.danger : color,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            ],
          ),
          if (a.negative) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.danger.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.danger.withOpacity(0.4)),
              ),
              child: Text(
                'الرصيد بالسالب: غالباً نسيتَ تسجيل سحب أو إيداع، '
                'أو الرصيد السابق غير صحيح.',
                style: TextStyle(
                    color: pal.danger,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (isCash)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _transfer(0),
                    icon: const Icon(Icons.south_west, size: 18),
                    label: const Text('إلى محفظة'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _transfer(2),
                    icon: const Icon(Icons.account_balance, size: 18),
                    label: const Text('سحب من البنك'),
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _transfer(0, walletId: a.wallet!.id),
                    child: const Text('إيداع من الكاش'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _transfer(1, walletId: a.wallet!.id),
                    child: const Text('إعادة للكاش'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// جملة رصيد جميع المحافظ (مجموع الباقي في كل محفظة)
  Widget _walletsTotalCard(CashDaySummary s) {
    final total = WalletService.round2(
        s.wallets.fold(0.0, (sum, w) => sum + w.closing));
    final color = total < -0.005 ? pal.danger : pal.success;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(Icons.account_balance_wallet, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text('جملة رصيد جميع المحافظ',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800)),
          ),
          Text(CurrencyFormatter.format(total),
              style: TextStyle(
                  color: color, fontSize: 17, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  String _accName(String kind, int? wid, CashDaySummary s) {
    if (kind == AccountKind.bank) return 'البنك';
    if (kind == AccountKind.cash) return 'كاش المنزل';
    for (final a in s.wallets) {
      if (a.wallet!.id == wid) return a.title;
    }
    return 'محفظة';
  }

  Widget _transfersCard(CashDaySummary s) {
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('تحويلات اليوم',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final t in s.transfers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'من ${_accName(t.fromKind, t.fromWalletId, s)} '
                      'إلى ${_accName(t.toKind, t.toWalletId, s)}'
                      '${(t.note ?? '').isEmpty ? '' : ' • ${t.note}'}',
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(CurrencyFormatter.format(t.amount),
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontWeight: FontWeight.w700)),
                  IconButton(
                    tooltip: 'تعديل',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.edit_outlined,
                        size: 18, color: pal.primaryBlue),
                    onPressed: () => _editTransfer(t),
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: pal.danger),
                    onPressed: () => _deleteTransfer(t),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(String label, double v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    color: pal.textSecondary, fontWeight: FontWeight.w500)),
          ),
          Text(CurrencyFormatter.format(v),
              style: TextStyle(
                  color: pal.textPrimary, fontWeight: FontWeight.w500)),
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

  Widget _srcChip(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }

  Widget _expenseTile(Expense e, CashDaySummary s) {
    String? walletName;
    for (final a in s.wallets) {
      if (a.wallet!.id == e.payWalletId) walletName = a.title;
    }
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
              if (!e.hasSource) ...[
                _tag('غير محدد', pal.warning),
                const SizedBox(width: 8),
              ],
              Text(CurrencyFormatter.format(e.amount),
                  style: TextStyle(
                      color: pal.primaryPink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _srcChip('كاش', e.paySource == PaySource.cash,
                  () => _setSource(e, PaySource.cash)),
              _srcChip(
                  e.paySource == PaySource.wallet
                      ? (walletName ?? 'محفظة')
                      : 'محفظة',
                  e.paySource == PaySource.wallet,
                  () => _setSource(e, PaySource.wallet)),
              _srcChip('بنك', e.paySource == PaySource.bank,
                  () => _setSource(e, PaySource.bank)),
            ],
          ),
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

/// نافذة تحويل: كاش ← محفظة، محفظة ← كاش، بنك ← كاش.
class _TransferSheet extends StatefulWidget {
  final AppPalette pal;
  final DateTime day;
  final List<Wallet> wallets;
  final int direction; // 0 كاش←محفظة، 1 محفظة←كاش، 2 بنك←كاش
  final int? walletId;
  final WalletService svc;
  final CashTransfer? existing; // عند التعديل
  final bool isToday;
  final String? lockedLabel; // وصف التحويل عند تعذّر تغيير اتجاهه

  const _TransferSheet({
    required this.pal,
    required this.day,
    required this.wallets,
    required this.direction,
    required this.walletId,
    required this.svc,
    this.existing,
    this.isToday = true,
    this.lockedLabel,
  });

  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  late int _dir;
  int? _walletId;
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  AppPalette get pal => widget.pal;

  bool get _editing => widget.existing != null;

  // تحويل باتجاه غير مدعوم في النافذة (مثل محفظة ← محفظة): نعدّل المبلغ والملاحظة فقط
  bool get _dirLocked => _editing && _dir == -1;

  static int _dirOf(CashTransfer t) {
    if (t.fromKind == AccountKind.cash && t.toKind == AccountKind.wallet) {
      return 0;
    }
    if (t.fromKind == AccountKind.wallet && t.toKind == AccountKind.cash) {
      return 1;
    }
    if (t.fromKind == AccountKind.bank && t.toKind == AccountKind.cash) {
      return 2;
    }
    return -1;
  }

  @override
  void initState() {
    super.initState();
    final t = widget.existing;
    final firstWallet =
        widget.wallets.isEmpty ? null : widget.wallets.first.id;
    if (t == null) {
      _dir = widget.direction;
      _walletId = widget.walletId ?? firstWallet;
    } else {
      _dir = _dirOf(t);
      _walletId = t.toKind == AccountKind.wallet
          ? t.toWalletId
          : (t.fromKind == AccountKind.wallet ? t.fromWalletId : firstWallet);
      _amountCtrl.text = _fmtNum(t.amount);
      _noteCtrl.text = t.note ?? '';
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = _parseAmount(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغاً صالحاً');
      return;
    }
    if (!_dirLocked && _dir != 2 && _walletId == null) {
      setState(() => _error = 'اختر المحفظة');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    final old = widget.existing;
    if (old != null) {
      await widget.svc.updateTransfer(
        id: old.id,
        fromKind: _dirLocked
            ? old.fromKind
            : (_dir == 0
                ? AccountKind.cash
                : (_dir == 1 ? AccountKind.wallet : AccountKind.bank)),
        fromWalletId: _dirLocked ? old.fromWalletId : (_dir == 1 ? _walletId : null),
        toKind: _dirLocked
            ? old.toKind
            : (_dir == 0 ? AccountKind.wallet : AccountKind.cash),
        toWalletId: _dirLocked ? old.toWalletId : (_dir == 0 ? _walletId : null),
        amount: amount,
        note: note,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
      return;
    }
    await widget.svc.addTransfer(
      day: widget.day,
      fromKind: _dir == 0
          ? AccountKind.cash
          : (_dir == 1 ? AccountKind.wallet : AccountKind.bank),
      fromWalletId: _dir == 1 ? _walletId : null,
      toKind: _dir == 0 ? AccountKind.wallet : AccountKind.cash,
      toWalletId: _dir == 0 ? _walletId : null,
      amount: amount,
      note: note,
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
            Text(_editing ? 'تعديل التحويل' : 'تحويل',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(DateHelper.formatArabic(widget.day),
                style: TextStyle(color: pal.textMuted, fontSize: 12)),
            if (_editing && !widget.isToday) ...[
              const SizedBox(height: 6),
              Text(
                'هذا التحويل في يوم غير اليوم؛ تعديله يغيّر أرصدة الأيام التالية.',
                style: TextStyle(
                    color: pal.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            if (_dirLocked) ...[
              Text(widget.lockedLabel ?? '',
                  style: TextStyle(
                      color: pal.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('اتجاه هذا التحويل ثابت؛ يمكنك تعديل المبلغ والملاحظة.',
                  style: TextStyle(color: pal.textMuted, fontSize: 12)),
            ] else
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('كاش ← محفظة'),
                    selected: _dir == 0,
                    onSelected: (_) => setState(() => _dir = 0),
                  ),
                  ChoiceChip(
                    label: const Text('محفظة ← كاش'),
                    selected: _dir == 1,
                    onSelected: (_) => setState(() => _dir = 1),
                  ),
                  ChoiceChip(
                    label: const Text('بنك ← كاش'),
                    selected: _dir == 2,
                    onSelected: (_) => setState(() => _dir = 2),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            if (!_dirLocked && _dir != 2) ...[
              DropdownButtonFormField<int>(
                value: widget.wallets.any((w) => w.id == _walletId)
                    ? _walletId
                    : null,
                dropdownColor: pal.cardElevated,
                items: widget.wallets
                    .map((w) =>
                        DropdownMenuItem(value: w.id, child: Text(w.name)))
                    .toList(),
                onChanged: (v) => setState(() => _walletId = v),
                decoration: const InputDecoration(
                    hintText: 'المحفظة',
                    prefixIcon: Icon(Icons.account_balance_wallet_outlined)),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _amountCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  hintText: 'المبلغ', prefixIcon: Icon(Icons.attach_money)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                  hintText: 'ملاحظة (اختياري)', prefixIcon: Icon(Icons.notes)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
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
                child: Text(_editing ? 'حفظ التعديل' : 'حفظ التحويل'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
