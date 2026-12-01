import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/category_style.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/expense_category.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../shared/widgets/gradient_button.dart';

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final cp = context.watch<CategoryProvider>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المصروفات'),
          bottom: TabBar(
            indicatorColor: pal.primaryPink,
            labelColor: pal.primaryPink,
            unselectedLabelColor: pal.textSecondary,
            tabs: [Tab(text: 'التصنيفات'), Tab(text: 'الأرشيف')],
          ),
        ),
        body: cp.loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(children: [
                _list(context, cp, archived: false),
                _list(context, cp, archived: true),
              ]),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _sheet(context),
          backgroundColor: pal.primaryPink,
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('تصنيف', style: TextStyle(color: Colors.white))),
      ),
    );
  }

  Widget _list(BuildContext context, CategoryProvider cp, {required bool archived}) {
    final pal = context.palette;
    final items = archived
        ? cp.categories.where((c) => c.archived).toList()
        : cp.categories;
    if (items.isEmpty) {
      return Center(
        child: Text(archived ? 'لا يوجد مؤرشف' : 'لا يوجد تصنيفات',
          style: TextStyle(color: pal.textSecondary)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (_, i) => _tile(context, items[i], cp, archived));
  }

  Widget _tile(BuildContext context, ExpenseCategory c, CategoryProvider cp, bool archived) {
    final pal = context.palette;
    final exp = context.watch<ExpenseProvider>();
    final cap = exp.capStatuses[c.id];
    final style = CategoryStyle.ofCategory(c);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    color: style.color.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(12)),
                  child: Icon(style.icon,
                    color: style.color, size: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name,
                        style: TextStyle(color: pal.textPrimary,
                          fontWeight: FontWeight.w700, fontSize: 15)),
                      Text(c.isFixed ? 'ثابت' : 'متغير',
                        style: TextStyle(color: pal.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  color: pal.cardElevated,
                  onSelected: (v) async {
                    switch (v) {
                      case 'edit': _sheet(context, existing: c); break;
                      case 'archive': await cp.archiveCategory(c.id!); break;
                      case 'restore': await cp.restoreCategory(c.id!); break;
                      case 'delete': await _delete(context, c, cp); break;
                    }
                  },
                  itemBuilder: (_) => [
                    if (!archived) const PopupMenuItem(value: 'edit', child: Text('تعديل')),
                    if (!archived) const PopupMenuItem(value: 'archive', child: Text('أرشفة')),
                    if (archived) const PopupMenuItem(value: 'restore', child: Text('استعادة')),
                    const PopupMenuItem(value: 'delete', child: Text('حذف')),
                  ]),
              ],
            ),
            if (c.hasCap && cap != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: cap.ratio.clamp(0.0, 1.0), minHeight: 8,
                  backgroundColor: pal.cardElevated,
                  valueColor: AlwaysStoppedAnimation(
                    cap.ratio >= 1 ? pal.danger :
                    cap.ratio >= 0.85 ? pal.warning : pal.primaryPink))),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(CurrencyFormatter.formatInt(cap.currentTotal),
                    style: TextStyle(
                      color: cap.ratio >= 1 ? pal.danger : pal.textSecondary,
                      fontSize: 12, fontWeight: FontWeight.w600)),
                  Text(' / ', style: TextStyle(color: pal.textMuted)),
                  Text(CurrencyFormatter.formatInt(cap.cap),
                    style: TextStyle(color: pal.textMuted, fontSize: 12)),
                  const Spacer(),
                  Text('${(cap.ratio * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      color: cap.ratio >= 1 ? pal.danger : pal.textSecondary,
                      fontSize: 12, fontWeight: FontWeight.w700)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, ExpenseCategory c, CategoryProvider cp) async {
    final pal = context.palette;
    final count = await cp.countExpenses(c.id!);
    if (!context.mounted) return;
    if (count == 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: pal.cardElevated,
          title: Text('حذف التصنيف',
            style: TextStyle(color: pal.textPrimary)),
          content: Text('حذف "${c.name}" نهائياً؟',
            style: TextStyle(color: pal.textSecondary)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(context, true),
              child: Text('حذف', style: TextStyle(color: pal.danger))),
          ]));
      if (ok == true) {
        await cp.deleteWithTransfer(categoryId: c.id!, targetCategoryId: null);
      }
      return;
    }

    final others = cp.categories.where((x) => x.id != c.id).toList();
    if (others.isEmpty) return;
    ExpenseCategory target = others.firstWhere((x) => x.name == 'أخرى',
      orElse: () => others.first);

    if (!context.mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: pal.cardElevated,
          title: Text('نقل المصروفات',
            style: TextStyle(color: pal.textPrimary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('لدى "${c.name}" \$count مصروفاً. اختر تصنيفاً لنقلها:',
                style: TextStyle(color: pal.textSecondary, fontSize: 13)),
              const SizedBox(height: 12),
              DropdownButtonFormField<ExpenseCategory>(
                value: target,
                dropdownColor: pal.cardElevated,
                items: others.map((t) => DropdownMenuItem(
                  value: t, child: Text(t.name))).toList(),
                onChanged: (v) => setS(() => target = v!),
                decoration: const InputDecoration(hintText: 'التصنيف البديل')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نقل وحذف')),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await cp.deleteWithTransfer(categoryId: c.id!, targetCategoryId: target.id);
    }
  }

  Future<void> _sheet(BuildContext context, {ExpenseCategory? existing}) async {
    final pal = context.palette;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final capCtrl = TextEditingController(text: existing?.cap?.toStringAsFixed(0) ?? '');
    String type = existing?.type ?? 'variable';
    String icon = existing?.icon ?? 'more_horiz';
    String? colorHex = existing?.color;
    String capMode = existing?.capMode ?? 'manual';
    String paceMode = existing?.paceMode ?? 'pace';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (modalCtx) => StatefulBuilder(
        builder: (modalCtx, setS) {
          // اللون المعروض: المختار، أو لون التصنيف الحالي، أو لون الإبراز
          final Color pick = CategoryStyle.colorFromHex(colorHex) ??
              (existing != null
                  ? CategoryStyle.ofCategory(existing).color
                  : pal.primaryPink);
          return Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(existing == null ? 'تصنيف جديد' : 'تعديل التصنيف',
                  style: TextStyle(color: pal.textPrimary,
                    fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                TextField(controller: nameCtrl,
                  decoration: const InputDecoration(hintText: 'اسم التصنيف')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: type,
                  dropdownColor: pal.cardElevated,
                  items: const [
                    DropdownMenuItem(value: 'fixed', child: Text('ثابت')),
                    DropdownMenuItem(value: 'variable', child: Text('متغير')),
                  ],
                  onChanged: (v) => setS(() => type = v!),
                  decoration: const InputDecoration(hintText: 'النوع')),
                if (type == 'variable') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: paceMode,
                    isExpanded: true,
                    dropdownColor: pal.cardElevated,
                    items: const [
                      DropdownMenuItem(value: 'pace', child: Text('يتكرر بوتيرة')),
                      DropdownMenuItem(value: 'once', child: Text('مرة واحدة (لا يتكرر)')),
                      DropdownMenuItem(value: 'irregular', child: Text('غير منتظم')),
                    ],
                    onChanged: (v) => setS(() => paceMode = v!),
                    decoration: const InputDecoration(
                      hintText: 'الاحتساب في «حسب وتيرتك»',
                      prefixIcon: Icon(Icons.speed_outlined))),
                  const SizedBox(height: 6),
                  Text(
                    paceMode == 'once'
                        ? 'يُحتسب بالمبلغ المصروف فعلاً فقط، دون افتراض تكراره حتى آخر الفترة (مثل ديون سابقة).'
                        : paceMode == 'irregular'
                            ? 'يُحتسب بالأكبر بين المصروف فعلاً ومتوسط الفترات السابقة (مثل العلاج أو الملابس).'
                            : 'يُمدَّد المصروف الفعلي بمعدله اليومي حتى آخر الفترة.',
                    style: TextStyle(
                        color: pal.textMuted, fontSize: 11, height: 1.5)),
                ],
                const SizedBox(height: 10),
                TextField(controller: capCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    hintText: 'سقف شهري (اختياري)',
                    prefixIcon: Icon(Icons.flag_outlined))),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: capMode,
                  dropdownColor: pal.cardElevated,
                  items: const [
                    DropdownMenuItem(value: 'manual', child: Text('سقف يدوي')),
                    DropdownMenuItem(value: 'auto', child: Text('تلقائي (متوسط 3 أشهر)')),
                  ],
                  onChanged: (v) => setS(() => capMode = v!),
                  decoration: const InputDecoration(hintText: 'طريقة السقف')),
                const SizedBox(height: 16),
                Text('الأيقونة',
                  style: TextStyle(color: pal.textSecondary, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: kCategoryIconOptions.map((ic) {
                    final sel = icon == ic;
                    return GestureDetector(
                      onTap: () => setS(() => icon = ic),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: sel ? pick.withOpacity(0.2) : pal.cardElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: sel ? Border.all(color: pick) : null),
                        child: Icon(categoryIconFrom(ic),
                          color: sel ? pick : pal.textSecondary,
                          size: 22)));
                  }).toList()),
                const SizedBox(height: 16),
                Text('اللون',
                  style: TextStyle(color: pal.textSecondary, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10, runSpacing: 10,
                  children: kCategoryColorOptions.map((argb) {
                    final sel = pick == Color(argb);
                    return GestureDetector(
                      onTap: () => setS(() => colorHex = CategoryStyle.hexOf(argb)),
                      child: Container(
                        width: 32, height: 32,
                        decoration: BoxDecoration(
                          color: Color(argb),
                          shape: BoxShape.circle,
                          border: sel
                              ? Border.all(color: pal.textPrimary, width: 3)
                              : null),
                        child: sel
                            ? const Icon(Icons.check, size: 18, color: Colors.white)
                            : null));
                  }).toList()),
                const SizedBox(height: 20),
                GradientButton(
                  label: 'حفظ',
                  onPressed: () async {
                    final n = nameCtrl.text.trim();
                    if (n.isEmpty) return;
                    final cap = double.tryParse(capCtrl.text.trim());
                    final cp = context.read<CategoryProvider>();
                    if (existing == null) {
                      final id = await cp.addCategory(
                        name: n, type: type, icon: icon, color: colorHex,
                        cap: cap, capMode: capMode, paceMode: paceMode);
                      if (id == -1 && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('الاسم مستخدم')));
                        return;
                      }
                    } else {
                      final ok = await cp.updateCategory(existing.copyWith(
                        name: n, type: type, icon: icon, color: colorHex,
                        cap: cap, clearCap: cap == null, capMode: capMode,
                        paceMode: paceMode));
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('الاسم مستخدم')));
                        return;
                      }
                    }
                    if (modalCtx.mounted) Navigator.pop(modalCtx);
                  }),
              ],
            ),
          ),
        );
        },
      ),
    );
  }
}
