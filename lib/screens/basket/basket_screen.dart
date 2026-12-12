import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../models/expense_category.dart';
import '../../models/expense_item.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../services/basket_service.dart';
import '../../services/item_service.dart';
import '../shared/widgets/expense_entry_sheet.dart';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

// يقبل الأرقام العربية والفاصلة العشرية العربية
double? _parse(String s) {
  var t = s.trim();
  if (t.isEmpty) return null;
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < arabic.length; i++) {
    t = t.replaceAll(arabic[i], '$i');
  }
  t = t.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
  return double.tryParse(t);
}

String _qtyText(double? qty, String? unit) {
  if (qty == null) return '';
  final u = (unit ?? '').trim();
  return u.isEmpty ? _fmt(qty) : '${_fmt(qty)} $u';
}

/// سلة التسوق: قائمة واحدة، تُبنى من دفتر الأصناف أو من الاقتراحات المستحقة،
/// مع شريط ميزانية مقابل المتبقي من سقف «بقالة».
class BasketScreen extends StatefulWidget {
  const BasketScreen({super.key});

  @override
  State<BasketScreen> createState() => _BasketScreenState();
}

class _BasketScreenState extends State<BasketScreen> {
  final _svc = BasketService();
  final _itemSvc = ItemService();

  List<BasketItem> _items = [];
  List<CatalogItem> _catalog = [];
  PlannedStats? _stats;
  bool _loading = true;
  int _horizon = 7; // مدى التوقع: 7 أسبوعية، 30 شهرية
  String _pickerQuery = ''; // بحث نافذة «من الدفتر» (خارج builder حتى لا يُصفَّر)

  AppPalette get pal => context.palette;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _svc.items();
    final catalog = await _itemSvc.catalog();
    final stats = await _itemSvc.plannedStats(days: 30);
    if (!mounted) return;
    setState(() {
      _items = items;
      _catalog = catalog;
      _stats = stats;
      _loading = false;
    });
  }

  /// «انتهيت»: يفتح شاشة المصروف معبّأة بالأصناف المشطوبة، وبعد الحفظ تُزال من السلة.
  Future<void> _finish() async {
    final checked = _items.where((i) => i.checked).toList();
    if (checked.isEmpty) return;
    final grocery = _groceryCat(context.read<CategoryProvider>().categories);
    final draft = ExpenseDraft(
      items: checked
          .map((i) => ExpenseItem(
                name: i.name,
                amount: i.amount,
                qty: i.qty,
                unit: i.unit,
              ))
          .toList(),
      basketKeys: _items.map((i) => i.nameKey).toSet(),
      categoryId: grocery?.id,
    );
    final result = await ExpenseEntrySheet.show(context, draft: draft);
    if (result == null || !mounted) return;
    // نُزيل من السلة المشطوب الذي حُفظ فعلاً (ما حُذف من الشاشة يبقى في السلة)
    final bought = checked
        .map((i) => i.nameKey)
        .where(result.savedItemKeys.contains)
        .toSet();
    await _svc.removeByKeys(bought);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل المصروف وإزالة ما اشتريته من السلة')));
  }

  ExpenseCategory? _groceryCat(List<ExpenseCategory> cats) {
    for (final c in cats) {
      if (c.name.trim() == 'بقالة') return c;
    }
    for (final c in cats) {
      if (c.name.contains('بقال')) return c;
    }
    return null;
  }

  double get _total => _items.fold<double>(0, (s, i) => s + i.amount);

  // ---------- إجراءات ----------

  Future<void> _addFromCatalogItem(CatalogItem c) async {
    final ok = await _svc.add(BasketItem(
      name: c.name,
      amount: c.lastAmount,
      qty: c.lastQty,
      unit: c.lastUnit,
    ));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('الصنف موجود في السلة')));
    }
    await _load();
  }

  Future<void> _addDue(DueItem d) => _addFromCatalogItem(d.item);

  Future<void> _toggle(BasketItem it, bool v) async {
    if (it.id == null) return;
    await _svc.setChecked(it.id!, v);
    await _load();
  }

  Future<void> _remove(BasketItem it) async {
    if (it.id == null) return;
    await _svc.remove(it.id!);
    await _load();
  }

  Future<void> _edit(BasketItem it) async {
    final amountCtrl =
        TextEditingController(text: it.amount > 0 ? _fmt(it.amount) : '');
    final qtyCtrl =
        TextEditingController(text: it.qty == null ? '' : _fmt(it.qty!));
    final unitCtrl = TextEditingController(text: it.unit ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.card,
        title: Text(it.name, style: TextStyle(color: pal.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: 'السعر المقدَّر'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: 'الكمية'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: unitCtrl,
                    decoration: const InputDecoration(hintText: 'الوحدة'),
                  ),
                ),
              ],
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
    if (saved == true) {
      final u = unitCtrl.text.trim();
      await _svc.update(BasketItem(
        id: it.id,
        name: it.name,
        nameKey: it.nameKey,
        amount: _parse(amountCtrl.text) ?? 0,
        qty: _parse(qtyCtrl.text),
        unit: u.isEmpty ? null : u,
        checked: it.checked,
      ));
      await _load();
    }
    amountCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
  }

  Future<void> _menu(String v) async {
    if (v == 'checked') {
      await _svc.removeChecked();
      await _load();
    } else if (v == 'clear') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: pal.card,
          title: const Text('تفريغ السلة؟'),
          content: const Text('سيُحذف كل ما في السلة.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('تفريغ')),
          ],
        ),
      );
      if (ok == true) {
        await _svc.clear();
        await _load();
      }
    }
  }

  void _showAddSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _AddItemSheet(pal: pal, svc: _svc, itemSvc: _itemSvc),
    ).then((_) => _load());
  }

  void _showCatalogPicker() {
    _pickerQuery = '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          final inKeys = _items.map((i) => i.nameKey).toSet();
          final key = ExpenseItem.normalizeName(_pickerQuery);
          final list = _catalog
              .where((c) => key.isEmpty || c.nameKey.contains(key))
              .toList()
            ..sort((a, b) => b.count.compareTo(a.count));
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('أضف من دفتر الأصناف',
                        style: TextStyle(
                            color: pal.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (v) => setSheet(() => _pickerQuery = v),
                      decoration: const InputDecoration(
                          hintText: 'ابحث عن صنف',
                          prefixIcon: Icon(Icons.search)),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: list.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                  _catalog.isEmpty
                                      ? 'الدفتر فارغ: فصّل أصناف مصروف بقالة أولاً.'
                                      : 'لا يوجد صنف بهذا الاسم',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: pal.textSecondary)),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: list.length,
                              itemBuilder: (_, i) {
                                final c = list[i];
                                final inBasket = inKeys.contains(c.nameKey);
                                return ListTile(
                                  dense: true,
                                  title: Text(c.name,
                                      style: TextStyle(color: pal.textPrimary)),
                                  subtitle: Text(
                                      'آخر سعر ${_fmt(c.lastAmount)} · سُجّل ${c.count} مرة',
                                      style: TextStyle(
                                          color: pal.textMuted, fontSize: 11)),
                                  trailing: Icon(
                                      inBasket
                                          ? Icons.check_circle
                                          : Icons.add_circle_outline,
                                      color: inBasket
                                          ? pal.success
                                          : pal.primaryBlue),
                                  onTap: inBasket
                                      ? null
                                      : () async {
                                          await _addFromCatalogItem(c);
                                          setSheet(() {});
                                        },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
  }

  // ---------- الواجهة ----------

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<CategoryProvider>().categories;
    final totals = context.watch<ExpenseProvider>().categoryTotals;
    final grocery = _groceryCat(cats);
    final double? remaining = (grocery != null && grocery.hasCap)
        ? grocery.cap! - (totals[grocery.id] ?? 0)
        : null;

    final inKeys = _items.map((i) => i.nameKey).toSet();
    final due = BasketService.due(_catalog, inKeys, _horizon, DateTime.now());
    final hasPatternData = _catalog
        .any((c) => c.purchaseDays >= BasketService.minPurchaseDays);
    final checkedCount = _items.where((i) => i.checked).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('سلة التسوق'),
        actions: [
          PopupMenuButton<String>(
            color: pal.card,
            onSelected: _menu,
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'checked',
                  child: Text('حذف المشطوب',
                      style: TextStyle(color: pal.textPrimary))),
              PopupMenuItem(
                  value: 'clear',
                  child: Text('تفريغ السلة',
                      style: TextStyle(color: pal.textPrimary))),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddSheet,
        icon: const Icon(Icons.add),
        label: const Text('صنف'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  _budgetCard(grocery, remaining),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                          _items.isEmpty
                              ? 'السلة'
                              : 'السلة (${_items.length}) · مشطوب $checkedCount',
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _showCatalogPicker,
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        label: const Text('من الدفتر'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_items.isEmpty)
                    _emptyNote(
                        'السلة فارغة. أضف صنفاً من زر «صنف»، أو من الدفتر، أو من المقترحات بالأسفل.')
                  else
                    ..._items.map(_itemRow),
                  if (checkedCount > 0) ...[
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _finish,
                        icon: const Icon(Icons.receipt_long, size: 18),
                        label: Text('انتهيت: سجّل مصروف المشطوب ($checkedCount)'),
                      ),
                    ),
                  ],
                  if (_stats != null) ...[
                    const SizedBox(height: 14),
                    _statsCard(_stats!),
                  ],
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Text('مقترح للشراء',
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700)),
                      const Spacer(),
                      ChoiceChip(
                        label: const Text('أسبوعية'),
                        selected: _horizon == 7,
                        onSelected: (_) => setState(() => _horizon = 7),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('شهرية'),
                        selected: _horizon == 30,
                        onSelected: (_) => setState(() => _horizon = 30),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!hasPatternData)
                    _emptyNote(
                        'لا اقتراحات بعد: يلزم أن يُسجَّل الصنف في ${BasketService.minPurchaseDays} أيام شراء مختلفة على الأقل لتحديد وتيرته. '
                        'حتى ذلك الحين ابنِ السلة يدوياً من الدفتر.')
                  else if (due.isEmpty)
                    _emptyNote('لا أصناف مستحقة خلال هذه الفترة.')
                  else
                    ...due.map(_dueRow),
                  const SizedBox(height: 12),
                  Text(
                      'يُقترح الصنف حين يبلغ ${(BasketService.dueRatio * 100).round()}% من متوسط الفاصل بين مشترياته '
                      '(خلال ${_horizon == 7 ? "أسبوع" : "شهر"} القادم). السعر المعروض هو آخر سعر سجّلته للسطر، وتعدّله بالضغط عليه.',
                      style: TextStyle(
                          color: pal.textMuted, fontSize: 11, height: 1.6)),
                ],
              ),
            ),
    );
  }

  Widget _budgetCard(ExpenseCategory? grocery, double? remaining) {
    final total = _total;
    final Color color;
    String line;
    double? ratio;
    if (grocery == null) {
      color = pal.primaryBlue;
      line = 'لا يوجد تصنيف «بقالة» للمقارنة.';
    } else if (remaining == null) {
      color = pal.primaryBlue;
      line = 'تصنيف ${grocery.name} بلا سقف، فلا مقارنة.';
    } else if (remaining <= 0) {
      color = pal.danger;
      line = 'سقف ${grocery.name} مستنفد بالفعل (تجاوز ${_fmt(-remaining)}).';
    } else {
      ratio = total / remaining;
      color = ratio >= 1 ? pal.danger : (ratio >= 0.75 ? pal.warning : pal.success);
      line = 'المتبقي من سقف ${grocery.name}: ${_fmt(remaining)}';
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('مجموع السلة',
                  style: TextStyle(color: pal.textSecondary, fontSize: 12)),
              const Spacer(),
              Text(_fmt(total),
                  style: TextStyle(
                      color: color, fontSize: 20, fontWeight: FontWeight.w800)),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0).toDouble(),
                minHeight: 6,
                backgroundColor: color.withOpacity(0.15),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(line, style: TextStyle(color: pal.textMuted, fontSize: 12)),
          if (_items.any((i) => i.amount <= 0))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('بعض البنود بلا سعر مقدَّر، فالمجموع أقل من الواقع.',
                  style: TextStyle(color: pal.warning, fontSize: 11)),
            ),
        ],
      ),
    );
  }

  Widget _statsCard(PlannedStats s) {
    final small = s.totalCount < 5;
    String text;
    if (s.totalCount == 0) {
      text = 'آخر 30 يوماً: لا مشتريات مسجّلة عبر «انتهيت» بعد، فلا مقارنة بين ما خططتَ له وما اشتريته.';
    } else if (small) {
      text = 'آخر 30 يوماً: ${s.totalCount} صنف فقط مسجّل عبر «انتهيت»، وهي عيّنة صغيرة لا يُبنى عليها حكم.';
    } else {
      text = 'آخر 30 يوماً: من القائمة ${_fmt(s.plannedAmount)} (${s.plannedCount} صنف) · '
          'خارج القائمة ${_fmt(s.outAmount)} (${s.outCount} صنف) = '
          '${(s.outShare * 100).round()}% من المبلغ خارج ما خططتَ له.';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.primaryBlue.withOpacity(0.25)),
      ),
      child: Text(text,
          style: TextStyle(color: pal.textSecondary, fontSize: 12, height: 1.7)),
    );
  }

  Widget _itemRow(BasketItem it) {
    final qty = _qtyText(it.qty, it.unit);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: pal.isLight ? pal.divider : Colors.white.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          Checkbox(
            value: it.checked,
            onChanged: (v) => _toggle(it, v ?? false),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _edit(it),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(it.name,
                        style: TextStyle(
                            color: it.checked ? pal.textMuted : pal.textPrimary,
                            fontWeight: FontWeight.w600,
                            decoration: it.checked
                                ? TextDecoration.lineThrough
                                : null)),
                    if (qty.isNotEmpty)
                      Text(qty,
                          style: TextStyle(color: pal.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ),
          ),
          InkWell(
            onTap: () => _edit(it),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(it.amount > 0 ? _fmt(it.amount) : 'بلا سعر',
                  style: TextStyle(
                      color: it.amount > 0 ? pal.primaryPink : pal.textMuted,
                      fontWeight: FontWeight.w700)),
            ),
          ),
          IconButton(
            tooltip: 'حذف',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 18, color: pal.textMuted),
            onPressed: () => _remove(it),
          ),
        ],
      ),
    );
  }

  Widget _dueRow(DueItem d) {
    final tag = d.dueNow ? 'مستحق الآن' : 'قريباً';
    final tagColor = d.dueNow ? pal.warning : pal.primaryBlue;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tagColor.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(d.item.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: pal.textPrimary,
                              fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: tagColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(tag,
                          style: TextStyle(
                              color: tagColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                    'آخر شراء قبل ${d.daysSince} يوماً · تشتريه كل ~${d.gap.round()} يوماً · آخر سعر ${_fmt(d.item.lastAmount)}',
                    style: TextStyle(
                        color: pal.textMuted, fontSize: 11, height: 1.5)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'أضف للسلة',
            icon: Icon(Icons.add_circle_outline, color: pal.primaryBlue),
            onPressed: () => _addDue(d),
          ),
        ],
      ),
    );
  }

  Widget _emptyNote(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(text,
            style: TextStyle(
                color: pal.textSecondary, fontSize: 12, height: 1.7)),
      );
}

/// نافذة إضافة صنف للسلة (اسم + سعر مقدَّر + كمية/وحدة اختياريتان، مع اقتراحات من مشترياتك).
class _AddItemSheet extends StatefulWidget {
  final AppPalette pal;
  final BasketService svc;
  final ItemService itemSvc;
  const _AddItemSheet(
      {required this.pal, required this.svc, required this.itemSvc});

  @override
  State<_AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<_AddItemSheet> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _qty = TextEditingController();
  final _unit = TextEditingController();
  Timer? _timer;
  List<ItemSuggestion> _sugg = [];
  String? _error;
  bool _saving = false;

  AppPalette get pal => widget.pal;

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _amount.dispose();
    _qty.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _onName(String _) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), () async {
      final q = _name.text;
      final list = q.trim().length < 2
          ? <ItemSuggestion>[]
          : await widget.itemSvc.suggest(q);
      if (!mounted || _name.text != q) return;
      setState(() => _sugg = list);
    });
  }

  void _apply(ItemSuggestion s) {
    setState(() {
      _name.text = s.name;
      if (_amount.text.trim().isEmpty) _amount.text = _fmt(s.lastAmount);
      if (s.lastQty != null && _qty.text.trim().isEmpty) {
        _qty.text = _fmt(s.lastQty!);
        _unit.text = s.lastUnit ?? '';
      }
      _sugg = [];
    });
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _error = 'اكتب اسم الصنف');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final u = _unit.text.trim();
    final ok = await widget.svc.add(BasketItem(
      name: n,
      amount: _parse(_amount.text) ?? 0,
      qty: _parse(_qty.text),
      unit: u.isEmpty ? null : u,
    ));
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _saving = false;
        _error = 'الصنف موجود في السلة';
      });
      return;
    }
    Navigator.pop(context);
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
            Text('إضافة صنف للسلة',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              autofocus: true,
              onChanged: _onName,
              decoration: const InputDecoration(hintText: 'الصنف'),
            ),
            if (_sugg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final s in _sugg)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${s.name} · ${_fmt(s.lastAmount)}',
                            style: const TextStyle(fontSize: 12)),
                        onPressed: () => _apply(s),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(hintText: 'السعر المقدَّر (اختياري)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qty,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: 'الكمية'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _unit,
                    decoration: const InputDecoration(hintText: 'الوحدة'),
                  ),
                ),
              ],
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
                child: const Text('أضف للسلة'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
