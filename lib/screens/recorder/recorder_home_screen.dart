import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/category_style.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../services/export_import_service.dart';
import '../../services/wallet_service.dart';
import '../shared/widgets/app_drawer.dart';
import '../shared/widgets/expense_entry_sheet.dart';
import 'my_wallet_screen.dart';
import 'widgets/wallet_ring.dart';

class RecorderHomeScreen extends StatefulWidget {
  const RecorderHomeScreen({super.key});
  @override
  State<RecorderHomeScreen> createState() => _RecorderHomeScreenState();
}

class _RecorderHomeScreenState extends State<RecorderHomeScreen> {
  final _walletSvc = WalletService();
  bool _initialLoad = true;
  AccountDay? _mine; // وضع محفظة المسجّل اليوم
  double _cashSpent = 0; // ما صُرف كاش اليوم
  String _sig = ''; // بصمة المصروفات لتحديث المحفظة تلقائياً عند أي تغيير

  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  Future<void> _loadAll() async {
    final appState = context.read<AppState>();
    await Future.wait([
      context.read<CategoryProvider>().load(),
      context.read<ExpenseProvider>().load(appState.payDay),
    ]);
    await _loadWallet();
    if (mounted) setState(() => _initialLoad = false);
  }

  Future<void> _loadWallet() async {
    final id = context.read<AppState>().myWalletId;
    AccountDay? mine;
    if (id != null) mine = await _walletSvc.accountForWallet(DateTime.now(), id);
    final cash = await _walletSvc.cashSpentOn(DateTime.now());
    if (!mounted) return;
    setState(() {
      _mine = mine;
      _cashSpent = cash;
    });
  }

  Future<void> _openWalletScreen() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const MyWalletScreen()));
    if (mounted) await _loadWallet();
  }

  Future<void> _fund({required bool opening}) async {
    final id = context.read<AppState>().myWalletId;
    if (id == null) return;
    final done =
        await WalletFundSheet.show(context, walletId: id, opening: opening);
    if (done == true) await _loadWallet();
  }

  Future<void> _exportMyExpenses() async {
    final appState = context.read<AppState>();
    final (start, end) = DateHelper.currentPeriod(appState.payDay);
    final file = await ExportImportService().exportPeriod(
      memberName: appState.userName,
      start: start,
      end: end,
      roleHint: appState.role,
    );
    if (mounted) {
      await Share.shareXFiles([XFile(file.path)], subject: 'تصدير مصروفاتي');
    }
  }

  // تعديل مصروف مسجَّل (نفس نموذج الإدخال)
  Future<void> _editExpense(Expense e) async {
    final result = await ExpenseEntrySheet.show(context, existing: e);
    if (result == null || !mounted) return;
    await _loadWallet();
  }

  Future<bool> _confirmDelete() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('حذف المصروف', style: TextStyle(color: pal.textPrimary)),
        content: Text('هل أنت متأكد من حذف هذا المصروف نهائياً؟',
            style: TextStyle(color: pal.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('حذف', style: TextStyle(color: pal.danger)),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final expense = context.watch<ExpenseProvider>();
    final todayExpenses = expense.recentExpenses
        .where((e) => e.date == DateHelper.toDbDate(DateTime.now()))
        .toList();
    final todayTotal =
        todayExpenses.fold<double>(0, (sum, e) => sum + e.amount);

    // أي تغيير في المصروفات (إضافة/تعديل/حذف) أو في المحفظة المختارة يحدّث البطاقة
    final sig = '${appState.myWalletId}|${Object.hashAll(expense.recentExpenses.map((e) => Object.hash(e.id, e.amount, e.paySource, e.payWalletId, e.date)))}';
    if (!_initialLoad && sig != _sig) {
      _sig = sig;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadWallet();
      });
    }

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: const Text('مسجّل المصروفات'),
        actions: [
          IconButton(
            icon: Icon(Icons.share, color: pal.primaryBlue),
            onPressed: _exportMyExpenses,
            tooltip: 'إرسال مصروفاتي للمدير',
          ),
        ],
      ),
      body: _initialLoad
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadAll,
              color: pal.primaryBlue,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _walletCard(),
                    const SizedBox(height: 14),
                    // بطاقة مصروفات اليوم
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [pal.cardElevated, pal.card],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                            color: pal.primaryPink.withOpacity(0.3)),
                      ),
                      child: Column(
                        children: [
                          Text('إجمالي مصروفات اليوم',
                              style: TextStyle(
                                  color: pal.textSecondary, fontSize: 14)),
                          const SizedBox(height: 8),
                          Text(
                            CurrencyFormatter.formatShort(todayTotal),
                            style: TextStyle(
                              color: pal.primaryPink,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (_cashSpent > 0.005) ...[
                            const SizedBox(height: 6),
                            Text(
                                'منها كاش: ${CurrencyFormatter.formatShort(_cashSpent)}',
                                style: TextStyle(
                                    color: pal.textMuted, fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Text('مصروفات اليوم',
                            style: TextStyle(
                                color: pal.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700)),
                        const Spacer(),
                        if (todayExpenses.isNotEmpty)
                          Text('اضغط للتعديل • اسحب للحذف',
                              style: TextStyle(
                                  color: pal.textMuted, fontSize: 11)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (todayExpenses.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text('لم تسجل أي مصروف اليوم',
                              style: TextStyle(color: pal.textSecondary)),
                        ),
                      )
                    else
                      ...todayExpenses.map((e) => _expenseTile(e)),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showQuickAdd(context),
        backgroundColor: pal.primaryPink,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('مصروف جديد',
            style:
                TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      ),
    );
  }

  // بطاقة المحفظة: الرصيد والمنصرف والباقي + حلقة العداد
  Widget _walletCard() {
    final a = _mine;
    if (a == null) {
      return InkWell(
        onTap: _openWalletScreen,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: pal.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: pal.primaryBlue.withOpacity(0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined,
                  color: pal.primaryBlue, size: 30),
              const SizedBox(width: 14),
              Expanded(
                child: Text('اختر محفظتك لتتبّع رصيدك ومنصرفك',
                    style: TextStyle(
                        color: pal.textPrimary, fontWeight: FontWeight.w600)),
              ),
              Icon(Icons.chevron_left, color: pal.textMuted),
            ],
          ),
        ),
      );
    }

    final needs = a.needsOpening;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [pal.cardElevated, pal.card],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: pal.primaryBlue.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _openWalletScreen,
            child: Row(
              children: [
                Icon(Icons.account_balance_wallet_outlined,
                    color: pal.primaryBlue, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(a.title,
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                ),
                Icon(Icons.chevron_left, color: pal.textMuted),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              WalletRing(
                available: a.available,
                spent: a.outflow,
                remaining: a.closing,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    _figure('الرصيد', a.available, pal.primaryBlue),
                    const SizedBox(height: 10),
                    _figure('المنصرف', a.outflow, pal.primaryPink),
                    const SizedBox(height: 10),
                    _figure('الباقي', a.closing,
                        a.negative ? pal.danger : pal.success),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (needs)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _fund(opening: true),
                icon: const Icon(Icons.add_card),
                label: const Text('تسجيل رصيد أول اليوم'),
              ),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => _fund(opening: false),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة رصيد'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _figure(String label, double value, Color color) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
            child: Text(label,
                style: TextStyle(color: pal.textSecondary, fontSize: 13))),
        Text(CurrencyFormatter.formatShort(value),
            style: TextStyle(
                color: color, fontSize: 14, fontWeight: FontWeight.w700)),
      ],
    );
  }

  String? _sourceLabel(Expense e) {
    if (e.paySource == PaySource.cash) return 'كاش';
    if (e.paySource == PaySource.wallet) return _mine?.title ?? 'محفظة';
    return null;
  }

  Widget _expenseTile(Expense e) {
    final style = CategoryStyle.resolve(
      context.read<CategoryProvider>(),
      categoryId: e.categoryId,
      fallbackName: e.categoryNameSnapshot,
    );
    final src = _sourceLabel(e);
    return Dismissible(
      key: ValueKey('rec_exp_${e.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: pal.danger,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) => _confirmDelete(),
      onDismissed: (_) async {
        await context.read<ExpenseProvider>().deleteExpense(e.id!);
        if (mounted) await _loadWallet();
      },
      child: InkWell(
        onTap: () => _editExpense(e),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: pal.isLight
                    ? pal.divider
                    : Colors.white.withOpacity(0.05)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                    color: style.color.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(style.icon, color: style.color, size: 20),
              ),
              const SizedBox(width: 12),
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
                          style:
                              TextStyle(color: pal.textMuted, fontSize: 11)),
                    if (src != null)
                      Text(src,
                          style: TextStyle(
                              color: pal.primaryBlue, fontSize: 11)),
                  ],
                ),
              ),
              Text(CurrencyFormatter.formatShort(e.amount),
                  style: TextStyle(
                      color: pal.primaryPink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  // النموذج المشترك نفسه؛ عند المسجّل يظهر فيه «تحميل المصروف على: كاش | محفظتي»
  Future<void> _showQuickAdd(BuildContext context) async {
    final result = await ExpenseEntrySheet.show(context);
    if (result == null || !mounted) return;
    await _loadAll(); // تحديث القائمة والمحفظة بعد الإضافة
  }
}
