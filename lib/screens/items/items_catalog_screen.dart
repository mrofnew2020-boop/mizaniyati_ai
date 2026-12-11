import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../models/expense_item.dart';
import '../../services/item_service.dart';

/// دفتر الأصناف: كل ما سجّلته من أصناف داخل المصروفات، بآخر سعر ومتوسطه ووتيرة شرائه.
/// يُحسب كله من بيانات الأصناف المسجّلة، ويبدأ فارغاً حتى تفصّل أول مصروف.
class ItemsCatalogScreen extends StatefulWidget {
  const ItemsCatalogScreen({super.key});

  @override
  State<ItemsCatalogScreen> createState() => _ItemsCatalogScreenState();
}

class _ItemsCatalogScreenState extends State<ItemsCatalogScreen> {
  final _svc = ItemService();
  final _searchCtrl = TextEditingController();

  List<CatalogItem> _items = [];
  bool _loading = true;
  int _sort = 0; // 0: الأكثر شراءً، 1: الأحدث، 2: الأعلى إنفاقاً
  String _query = '';

  AppPalette get pal => context.palette;

  /// أقل عدد مرات شراء قبل عرض الوتيرة أو المقارنة بالمتوسط (عيّنة أصغر = لا استنتاج).
  static const int _minForPattern = 3;

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _svc.catalog();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  List<CatalogItem> get _visible {
    final key = ExpenseItem.normalizeName(_query);
    final list = _items
        .where((i) => key.isEmpty || i.nameKey.contains(key))
        .toList();
    switch (_sort) {
      case 1:
        list.sort((a, b) => b.lastDate.compareTo(a.lastDate));
        break;
      case 2:
        list.sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
        break;
      default:
        list.sort((a, b) => b.count.compareTo(a.count));
    }
    return list;
  }

  /// نص الكمية والوحدة (مثل: 2 كيلو)، أو فارغ إن لم تُسجَّل.
  static String _qtyText(double? qty, String? unit) {
    if (qty == null) return '';
    final u = (unit ?? '').trim();
    return u.isEmpty ? _fmt(qty) : '${_fmt(qty)} $u';
  }

  String _sinceText(String date) {
    final d = DateTime.tryParse(date);
    if (d == null) return '';
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(d.year, d.month, d.day))
        .inDays;
    if (days <= 0) return 'اليوم';
    if (days == 1) return 'أمس';
    return 'قبل $days يوماً';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(title: const Text('دفتر الأصناف')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      hintText: 'ابحث عن صنف',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('الأكثر شراءً'),
                          selected: _sort == 0,
                          onSelected: (_) => setState(() => _sort = 0),
                        ),
                        ChoiceChip(
                          label: const Text('الأحدث'),
                          selected: _sort == 1,
                          onSelected: (_) => setState(() => _sort = 1),
                        ),
                        ChoiceChip(
                          label: const Text('الأعلى إنفاقاً'),
                          selected: _sort == 2,
                          onSelected: (_) => setState(() => _sort = 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: visible.isEmpty
                        ? _empty()
                        : ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                            children: [
                              ...visible.map(_itemCard),
                              const SizedBox(height: 8),
                              Text(
                                'الأسعار هي سعر السطر كما سجّلته، فقد تختلف إن اختلفت الكمية. '
                                'تظهر الوتيرة والمقارنة بالمتوسط بعد $_minForPattern مرات شراء على الأقل.',
                                style: TextStyle(
                                    color: pal.textMuted, fontSize: 11, height: 1.6),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _empty() {
    final searching = _query.trim().isNotEmpty;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 40),
        Icon(Icons.shopping_basket_outlined, size: 48, color: pal.textMuted),
        const SizedBox(height: 12),
        Text(
          searching
              ? 'لا يوجد صنف بهذا الاسم'
              : 'لا توجد أصناف مسجّلة بعد',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (!searching)
          Text(
            'اضغط «تفصيل الأصناف» عند تسجيل مصروف بقالة وأضف الأصناف وأسعارها. '
            'يبدأ الدفتر من أول مصروف تفصّله، وتظهر فائدته الحقيقية بعد أسابيع من التسجيل.',
            textAlign: TextAlign.center,
            style: TextStyle(color: pal.textSecondary, fontSize: 13, height: 1.7),
          ),
      ],
    );
  }

  Widget _itemCard(CatalogItem it) {
    final enough = it.count >= _minForPattern;
    final lastQtyText = _qtyText(it.lastQty, it.lastUnit);
    final lines = <String>[
      'آخر سعر ${_fmt(it.lastAmount)}'
          '${lastQtyText.isEmpty ? "" : " ($lastQtyText)"}'
          ' · المتوسط ${_fmt(it.avgAmount)}',
      'سُجّل ${it.count} مرة · آخر شراء ${_sinceText(it.lastDate)}',
    ];
    if (enough && it.avgGapDays != null && it.avgGapDays! > 0) {
      lines.add('تشتريه تقريباً كل ${it.avgGapDays!.round()} يوماً');
    } else if (!enough) {
      lines.add('بيانات قليلة لتحديد وتيرة الشراء');
    }
    if (enough && it.avgAmount > 0) {
      final diff = (it.lastAmount - it.avgAmount) / it.avgAmount * 100;
      if (diff.abs() >= 10) {
        lines.add(diff > 0
            ? 'آخر سعر أعلى من متوسطك بنحو ${diff.round()}%'
            : 'آخر سعر أقل من متوسطك بنحو ${(-diff).round()}%');
      }
    }

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _showHistory(it),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: pal.isLight ? pal.divider : Colors.white.withOpacity(0.05)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.name,
                      style: TextStyle(
                          color: pal.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14)),
                  const SizedBox(height: 4),
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(l,
                          style: TextStyle(
                              color: pal.textMuted, fontSize: 11, height: 1.5)),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(CurrencyFormatter.formatShort(it.totalSpent),
                    style: TextStyle(
                        color: pal.primaryPink,
                        fontWeight: FontWeight.w800,
                        fontSize: 14)),
                const SizedBox(height: 2),
                Text('إجمالي ما أنفقته',
                    style: TextStyle(color: pal.textMuted, fontSize: 9)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showHistory(CatalogItem it) async {
    final history = await _svc.history(it.nameKey);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.name,
                    style: TextStyle(
                        color: pal.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('تاريخ مشترياتك (${history.length})',
                    style: TextStyle(color: pal.textSecondary, fontSize: 12)),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: history.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: pal.divider),
                    itemBuilder: (_, i) {
                      final h = history[i];
                      final d = DateTime.tryParse(h.date);
                      final qtyText = _qtyText(h.qty, h.unit);
                      final qty = qtyText.isEmpty ? '' : ' · $qtyText';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${d == null ? h.date : DateHelper.formatArabic(d)}$qty',
                                style: TextStyle(
                                    color: pal.textSecondary, fontSize: 13),
                              ),
                            ),
                            Text(_fmt(h.amount),
                                style: TextStyle(
                                    color: pal.primaryPink,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
