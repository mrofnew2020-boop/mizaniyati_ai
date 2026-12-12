import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/glass.dart';
import '../../../providers/app_state.dart';
import '../../../services/wallet_service.dart';
import '../../analysis/analysis_screen.dart';
import '../../ai/ai_assistant_screen.dart';
import '../../backup/backup_screen.dart';
import '../../basket/basket_screen.dart';
import '../../cashbook/cash_wallets_screen.dart';
import '../../expenses/expenses_screen.dart';
import '../../expenses/expense_history_screen.dart';
import '../../import/import_review_screen.dart';
import '../../income/income_screen.dart';
import '../../inventory/inventory_screen.dart';
import '../../items/items_catalog_screen.dart';
import '../../offers/offers_screen.dart';
import '../../profile/profile_screen.dart';
import '../../recorder/my_wallet_screen.dart';
import '../../reminders/reminders_screen.dart';
import '../../scenarios/scenarios_screen.dart';

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  // المدير يرسل قائمة أسماء المحافظ للمسجّل (بدون أي أرصدة)
  Future<void> _shareWallets(BuildContext context) async {
    Navigator.pop(context);
    final file = await WalletService().exportWalletList();
    await Share.shareXFiles([XFile(file.path)],
        subject: 'قائمة المحافظ للمسجّل');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final appState = context.watch<AppState>();
    final isManager = appState.isManager;
    final name = appState.userName.isNotEmpty
        ? appState.userName
        : (isManager ? 'مدير الميزانية' : 'عضو');

    return Drawer(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      // لوح زجاجي: تمويه الشاشة خلفه + تدرج أبيض شفاف + حافة داخلية لامعة
      child: ClipRRect(
        borderRadius: const BorderRadiusDirectional.only(
          topEnd: Radius.circular(30),
          bottomEnd: Radius.circular(30),
        ),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: GlassStyle.drawerBlur, sigmaY: GlassStyle.drawerBlur),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  p.glassBase.withOpacity(p.drawerFillTop),
                  p.glassBase.withOpacity(p.drawerFillBottom),
                ],
              ),
              border: BorderDirectional(
                end: BorderSide(color: p.drawerBorder),
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        p.primaryBlue.withOpacity(p.headerOpacity),
                        p.primaryPink.withOpacity(p.headerOpacity),
                      ]),
                      border: Border(
                        bottom: BorderSide(color: p.hairline),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundColor: Colors.white.withOpacity(0.22),
                          child: const Icon(Icons.person, color: Colors.white, size: 34)),
                        const SizedBox(height: 12),
                        Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: Colors.white.withOpacity(0.22), borderRadius: BorderRadius.circular(10)),
                              child: Text(isManager ? 'مدير الميزانية' : 'مسجّل مصروفات', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(width: 10),
                            const Text('الإصدار: 1.2',
                              style: TextStyle(color: Colors.white70, fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // القائمة قابلة للتمرير حتى يبقى «تغيير الدور» ظاهراً دائماً في الأسفل
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(top: 8),
                      children: [
                        _item(context, icon: Icons.dashboard_outlined, label: 'الرئيسية', selected: true, onTap: () => Navigator.pop(context)),
                        if (isManager) ...[
                          _item(context, icon: Icons.trending_up, label: 'الدخل', screen: const IncomeScreen()),
                          _item(context, icon: Icons.shopping_cart_outlined, label: 'المصروفات', screen: const ExpensesScreen()),
                          _item(context, icon: Icons.history, label: 'سجل المصروفات', screen: const ExpenseHistoryScreen()),
                          _item(context, icon: Icons.shopping_basket_outlined, label: 'دفتر الأصناف', screen: const ItemsCatalogScreen()),
                          _item(context, icon: Icons.playlist_add_check, label: 'سلة التسوق', screen: const BasketScreen()),
                          _item(context, icon: Icons.local_offer_outlined, label: 'العروض', screen: const OffersScreen()),
                          _item(context, icon: Icons.fact_check_outlined, label: 'الجرد', screen: const InventoryScreen()),
                          _item(context, icon: Icons.account_balance_wallet_outlined, label: 'النقدية والمحافظ', screen: const CashWalletsScreen()),
                          _item(context, icon: Icons.ios_share, label: 'تصدير المحافظ للمسجّل', onTap: () => _shareWallets(context)),
                          _item(context, icon: Icons.insights, label: 'السيناريوهات', screen: const ScenariosScreen()),
                          _item(context, icon: Icons.analytics_outlined, label: 'التحليل', screen: const AnalysisScreen()),
                          _item(context, icon: Icons.auto_awesome, label: 'المستشار الذكي', screen: const AiAssistantScreen()),
                          _item(context, icon: Icons.download_outlined, label: 'استيراد مصروفات', screen: const ImportReviewScreen()),
                        ] else ...[
                          _item(context, icon: Icons.account_balance_wallet_outlined, label: 'محفظتي', screen: const MyWalletScreen()),
                          _item(context, icon: Icons.history, label: 'سجل المصروفات', screen: const ExpenseHistoryScreen()),
                          _item(context, icon: Icons.shopping_cart_outlined, label: 'المصروفات', screen: const ExpensesScreen()),
                        ],
                        _item(context, icon: Icons.person_outline, label: 'الملف الشخصي', screen: const ProfileScreen()),
                        if (isManager) ...[
                          _item(context, icon: Icons.backup_outlined, label: 'النسخ الاحتياطي', screen: const BackupScreen()),
                          _item(context, icon: Icons.notifications_active_outlined, label: 'التذكيرات', screen: const RemindersScreen()),
                        ],
                      ],
                    ),
                  ),
                  Divider(color: p.hairline),
                  _item(context, icon: Icons.logout, label: 'تغيير الدور',
                    onTap: () async {
                      await context.read<AppState>().resetRole();
                      if (context.mounted) Navigator.pop(context);
                    }),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, {required IconData icon, required String label, Widget? screen, VoidCallback? onTap, bool selected = false}) {
    final p = context.palette;
    final color = selected ? p.primaryBlue : p.textPrimary;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      decoration: selected
          ? BoxDecoration(
              color: p.primaryBlue.withOpacity(0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.primaryBlue.withOpacity(0.4)),
              boxShadow: [
                BoxShadow(color: p.primaryBlue.withOpacity(p.isLight ? 0.10 : 0.25), blurRadius: 18),
              ],
            )
          : null,
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Icon(icon, color: color),
        title: Text(label, style: TextStyle(color: color, fontWeight: selected ? FontWeight.w700 : FontWeight.w600)),
        onTap: onTap ?? () {
          Navigator.pop(context);
          if (screen != null) Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
        },
      ),
    );
  }
}
