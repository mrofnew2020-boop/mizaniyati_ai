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

  Future<void> _deleteTransfer(CashTransfer t) async {
    await _svc.deleteTransfer(t.id);
    if (mounted) _load(spinner: false);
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
