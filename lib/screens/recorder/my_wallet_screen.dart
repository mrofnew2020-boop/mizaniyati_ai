import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/wallet.dart';
import '../../providers/app_state.dart';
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

const _openingNote = 'رصيد أول اليوم';

/// شاشة «محفظتي» عند المسجّل.
class MyWalletScreen extends StatefulWidget {
  const MyWalletScreen({super.key});

  @override
  State<MyWalletScreen> createState() => _MyWalletScreenState();
}

class _MyWalletScreenState extends State<MyWalletScreen> {
  final _svc = WalletService();
  List<Wallet> _wallets = [];
  AccountDay? _mine;
  List<CashTransfer> _funding = [];
  bool _loading = true;

  AppPalette get pal => context.palette;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final wallets = await _svc.getWallets();
    AccountDay? mine;
    List<CashTransfer> funding = [];
    final id = app.myWalletId;
    if (id != null) {
      mine = await _svc.accountForWallet(DateTime.now(), id);
      funding = await _svc.walletFundingOn(DateTime.now(), id);
    }
    if (!mounted) return;
    setState(() {
      _wallets = wallets;
      _mine = mine;
      _funding = funding;
      _loading = false;
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _import() async {
    final res = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    final path = res?.files.single.path;
    if (path == null) return;
    final n = await _svc.importWalletList(path);
    if (!mounted) return;
    if (n == null) {
      _snack('الملف ليس قائمة محافظ صالحة');
      return;
    }
    await context.read<AppState>().setWalletsImported(true);
    await _load();
    if (mounted) _snack('تم استيراد $n محفظة');
  }

  Future<void> _choose(Wallet w) async {
    await context.read<AppState>().setMyWalletId(w.id);
    await _load();
  }

  Future<void> _changeWallet() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تغيير المحفظة'),
        content: const Text(
            'ستختار محفظة أخرى لحسابك. لن تُحذف أي بيانات مسجّلة.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<AppState>().setMyWalletId(null);
    await _load();
  }

  Future<void> _fund({required bool opening}) async {
    final id = context.read<AppState>().myWalletId;
    if (id == null) return;
    final done =
        await WalletFundSheet.show(context, walletId: id, opening: opening);
    if (done == true) await _load();
  }

  String _sourceName(CashTransfer t) {
    if (t.fromKind == AccountKind.cash) return 'كاش المنزل';
    if (t.fromKind == AccountKind.bank) return 'البنك';
    for (final w in _wallets) {
      if (w.id == t.fromWalletId) return w.name;
    }
    return 'محفظة';
  }

  Future<void> _editFunding(CashTransfer t) async {
    final id = context.read<AppState>().myWalletId;
    if (id == null) return;
    final done = await WalletFundSheet.show(context,
        walletId: id, opening: false, edit: t);
    if (done == true) await _load();
  }

  Future<void> _deleteFunding(CashTransfer t) async {
    final mine = _mine;
    final after =
        mine == null ? null : WalletService.round2(mine.closing - t.amount);
    final isOpening = (t.note ?? '') == _openingNote;
    final openingNote =
        isOpening ? '\nوسيُطلب منك تسجيل رصيد أول اليوم من جديد.' : '';
    final negNote = (after != null && after < -0.005)
        ? '\n\nتنبيه: بعد الحذف سيصير رصيد محفظتك '
            '${CurrencyFormatter.format(after)} (بالسالب).'
        : '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الرصيد المضاف؟'),
        content: Text(
            'المبلغ: ${CurrencyFormatter.format(t.amount)}  •  '
            'المصدر: ${_sourceName(t)}\n'
            'سيُخصم هذا المبلغ من رصيد محفظتك.$openingNote$negNote',
            style: const TextStyle(height: 1.5)),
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
    if (ok != true || !mounted) return;
    await _svc.deleteTransfer(t.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('محفظتي'),
        actions: [
          IconButton(
            tooltip: 'تحديث قائمة المحافظ من ملف',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: _import,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (!app.walletsImported)
                    _importCard()
                  else if (_mine == null)
                    _chooseCard()
                  else
                    _summaryCard(_mine!),
                ],
              ),
            ),
    );
  }

  Widget _box({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: pal.divider),
        ),
        child: child,
      );

  Widget _importCard() {
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('استيراد قائمة المحافظ',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
              'اطلب من مدير الميزانية إرسال ملف المحافظ '
              '(من القائمة الجانبية: تصدير المحافظ للمسجّل)، ثم اختره من هنا.',
              style: TextStyle(color: pal.textSecondary, fontSize: 13)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _import,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('اختيار ملف المحافظ'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chooseCard() {
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('اختر محفظتك',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final w in _wallets)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                tileColor: pal.cardElevated,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                leading: Icon(Icons.account_balance_wallet_outlined,
                    color: pal.primaryBlue),
                title: Text(w.name,
                    style: TextStyle(
                        color: pal.textPrimary, fontWeight: FontWeight.w600)),
                onTap: () => _choose(w),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(String label, double value,
      {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: pal.textSecondary,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
          Text(CurrencyFormatter.format(value),
              style: TextStyle(
                  color: color ?? pal.textPrimary,
                  fontSize: bold ? 17 : 14,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _summaryCard(AccountDay a) {
    final needs = a.needsOpening;
    return Column(
      children: [
        _box(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_balance_wallet_outlined,
                      color: pal.primaryBlue),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(a.title,
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800))),
                  TextButton(
                      onPressed: _changeWallet, child: const Text('تغيير')),
                ],
              ),
              const Divider(),
              _row('رصيد أول اليوم', a.opening),
              _row('المضاف اليوم', a.transfersIn),
              _row('المتاح اليوم', a.available),
              _row('المنصرف', a.outflow, color: pal.primaryPink),
              const Divider(),
              _row('الباقي في المحفظة', a.closing,
                  bold: true, color: a.negative ? pal.danger : pal.success),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (needs)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.warning.withOpacity(0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
                'لا يوجد رصيد مرحَّل من نهاية أمس. سجّل رصيد أول اليوم.',
                style: TextStyle(color: pal.textPrimary, fontSize: 13)),
          ),
        SizedBox(
          width: double.infinity,
          child: needs
              ? ElevatedButton.icon(
                  onPressed: () => _fund(opening: true),
                  icon: const Icon(Icons.add_card),
                  label: const Text('تسجيل رصيد أول اليوم'),
                )
              : OutlinedButton.icon(
                  onPressed: () => _fund(opening: false),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة رصيد'),
                ),
        ),
        if (_funding.isNotEmpty) ...[
          const SizedBox(height: 12),
          _fundingCard(),
        ],
      ],
    );
  }

  /// قائمة الأرصدة المضافة اليوم مع تعديل وحذف لكل منها.
  Widget _fundingCard() {
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('الأرصدة المضافة اليوم',
              style: TextStyle(
                  color: pal.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final t in _funding)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('من ${_sourceName(t)}',
                            style: TextStyle(
                                color: pal.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                        if ((t.note ?? '') == _openingNote)
                          Text(_openingNote,
                              style: TextStyle(
                                  color: pal.textMuted, fontSize: 11)),
                      ],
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
                    onPressed: () => _editFunding(t),
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: pal.danger),
                    onPressed: () => _deleteFunding(t),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// نافذة تسجيل رصيد أول اليوم أو إضافة رصيد، مع اختيار المصدر (كاش | محفظة أخرى).
class WalletFundSheet {
  WalletFundSheet._();

  static Future<bool?> show(BuildContext context,
      {required int walletId, required bool opening, CashTransfer? edit}) {
    final pal = context.palette;
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _FundBody(
          pal: pal, walletId: walletId, opening: opening, edit: edit),
    );
  }
}

class _FundBody extends StatefulWidget {
  final AppPalette pal;
  final int walletId;
  final bool opening;
  final CashTransfer? edit; // عند التعديل
  const _FundBody(
      {required this.pal,
      required this.walletId,
      required this.opening,
      this.edit});

  @override
  State<_FundBody> createState() => _FundBodyState();
}

class _FundBodyState extends State<_FundBody> {
  final _svc = WalletService();
  final _ctrl = TextEditingController();
  List<Wallet> _others = [];
  String _from = AccountKind.cash;
  int? _fromWalletId;
  String? _error;
  bool _saving = false;

  AppPalette get pal => widget.pal;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _ctrl.text = _fmtNum(e.amount);
      _from = e.fromKind;
      _fromWalletId = e.fromKind == AccountKind.wallet ? e.fromWalletId : null;
    }
    _loadOthers();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // المحفظة التي اختارها المسجّل لا تظهر هنا، تظهر باقي المحافظ فقط
  Future<void> _loadOthers() async {
    final all = await _svc.getWallets();
    if (!mounted) return;
    setState(() {
      _others = all.where((w) => w.id != widget.walletId).toList();
    });
  }

  void _pickFrom(String kind) {
    setState(() {
      _from = kind;
      if (kind == AccountKind.wallet && _fromWalletId == null) {
        _fromWalletId = _others.isEmpty ? null : _others.first.id;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = _parseAmount(_ctrl.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب المبلغ');
      return;
    }
    if (_from == AccountKind.wallet && _fromWalletId == null) {
      setState(() => _error = 'اختر المحفظة المصدر');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final e = widget.edit;
    if (e != null) {
      await _svc.updateTransfer(
        id: e.id,
        fromKind: _from,
        fromWalletId: _from == AccountKind.wallet ? _fromWalletId : null,
        toKind: AccountKind.wallet,
        toWalletId: widget.walletId,
        amount: amount,
        note: e.note,
      );
    } else {
      await _svc.fundWallet(
        day: DateTime.now(),
        walletId: widget.walletId,
        amount: amount,
        fromKind: _from,
        fromWalletId: _from == AccountKind.wallet ? _fromWalletId : null,
        asOpening: widget.opening,
      );
    }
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
            Text(
                widget.edit != null
                    ? ((widget.edit!.note ?? '') == _openingNote
                        ? 'تعديل رصيد أول اليوم'
                        : 'تعديل الرصيد المضاف')
                    : (widget.opening ? 'رصيد أول اليوم' : 'إضافة رصيد'),
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  hintText: 'المبلغ', prefixIcon: Icon(Icons.attach_money)),
            ),
            const SizedBox(height: 16),
            Text('مصدر الرصيد',
                style: TextStyle(
                    color: pal.textPrimary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('كاش'),
                  selected: _from == AccountKind.cash,
                  onSelected: (_) => _pickFrom(AccountKind.cash),
                ),
                ChoiceChip(
                  label: const Text('محفظة'),
                  selected: _from == AccountKind.wallet,
                  onSelected: (_) => _pickFrom(AccountKind.wallet),
                ),
                if (widget.edit?.fromKind == AccountKind.bank)
                  ChoiceChip(
                    label: const Text('بنك'),
                    selected: _from == AccountKind.bank,
                    onSelected: (_) => _pickFrom(AccountKind.bank),
                  ),
              ],
            ),
            if (_from == AccountKind.wallet) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                value: _others.any((w) => w.id == _fromWalletId)
                    ? _fromWalletId
                    : null,
                dropdownColor: pal.cardElevated,
                items: _others
                    .map((w) =>
                        DropdownMenuItem(value: w.id, child: Text(w.name)))
                    .toList(),
                onChanged: (v) => setState(() => _fromWalletId = v),
                decoration: const InputDecoration(
                    hintText: 'اختر المحفظة',
                    prefixIcon: Icon(Icons.account_balance_wallet_outlined)),
              ),
            ],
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
                child: Text(widget.edit != null ? 'حفظ التعديل' : 'حفظ'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
