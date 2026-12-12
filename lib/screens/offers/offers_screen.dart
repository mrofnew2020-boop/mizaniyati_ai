import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/date_helper.dart';
import '../../services/item_service.dart';
import '../../services/offer_service.dart';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _dm(DateTime d) => '${d.day}/${d.month}';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

// يقبل الأرقام العربية والفاصلة العشرية العربية
double? _parseNum(String s) {
  var t = s.trim();
  if (t.isEmpty) return null;
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < arabic.length; i++) {
    t = t.replaceAll(arabic[i], '$i');
  }
  t = t.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
  return double.tryParse(t);
}

/// تقويم العروض: الجارية والقادمة، مع مقارنة سعر العرض بمتوسط ما دفعته أنت فعلاً.
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key});

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  final _svc = OfferService();
  final _itemSvc = ItemService();

  List<Offer> _offers = [];
  Map<String, CatalogItem> _catalog = {};
  bool _loading = true;

  /// أقل عدد أيام شراء قبل المقارنة بمتوسطك (عيّنة أصغر = لا مقارنة).
  static const int _minDays = 3;

  AppPalette get pal => context.palette;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _svc.purgeExpired();
    final offers = await _svc.current();
    final cat = await _itemSvc.catalog();
    if (!mounted) return;
    setState(() {
      _offers = offers;
      _catalog = {for (final c in cat) c.nameKey: c};
      _loading = false;
    });
  }

  Future<void> _openSheet({Offer? existing}) async {
    final stores = await _svc.recentStores();
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _OfferSheet(
        pal: pal,
        svc: _svc,
        itemSvc: _itemSvc,
        stores: stores,
        existing: existing,
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(Offer o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.card,
        title: const Text('حذف العرض؟'),
        content: Text('${o.name} — ${o.store}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true && o.id != null) {
      await _svc.delete(o.id!);
      await _load();
    }
  }

  /// مقارنة سعر العرض بمتوسط ما دفعته. تُرجع النص ولونه.
  (String, Color) _compare(Offer o) {
    final c = _catalog[o.nameKey];
    if (c == null || c.purchaseDays < _minDays) {
      return (
        'ليس من مشترياتك المعتادة (أقل من $_minDays أيام شراء مسجّلة)، فلا يُحتسب توفيراً.',
        pal.textMuted
      );
    }
    final diff = (c.avgAmount - o.price) / c.avgAmount * 100;
    if (diff >= 10) {
      return (
        'أقل من متوسط ما دفعته (${_fmt(c.avgAmount)}) بنحو ${diff.round()}% — تقريبي، قد تختلف الكمية.',
        pal.success
      );
    }
    if (diff <= -10) {
      return (
        'أعلى من متوسط ما دفعته (${_fmt(c.avgAmount)}) بنحو ${(-diff).round()}%، فليس عرضاً لصالحك.',
        pal.danger
      );
    }
    return ('قريب من متوسط ما دفعته (${_fmt(c.avgAmount)}).', pal.textSecondary);
  }

  @override
  Widget build(BuildContext context) {
    final today = _day(DateTime.now());
    final active = _offers
        .where((o) => !_day(o.start).isAfter(today))
        .toList();
    final upcoming =
        _offers.where((o) => _day(o.start).isAfter(today)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('العروض')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openSheet(),
        icon: const Icon(Icons.add),
        label: const Text('عرض'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (_offers.isEmpty)
                    _note(
                        'لا عروض مسجّلة. اضغط «عرض» وأدخل ما في ملصق المتجر: المتجر والصنف وسعر العرض ومدته. '
                        'وتظهر هنا مقارنته بمتوسط ما دفعته فعلاً لنفس الصنف.')
                  else ...[
                    if (active.isNotEmpty) ...[
                      _title('جارية الآن (${active.length})'),
                      ...active.map((o) => _card(o, today)),
                    ],
                    if (upcoming.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _title('قادمة (${upcoming.length})'),
                      ...upcoming.map((o) => _card(o, today)),
                    ],
                  ],
                  const SizedBox(height: 12),
                  Text(
                      'تُحذف العروض المنتهية تلقائياً بعد 30 يوماً. المقارنة بمتوسطك لا تظهر إلا للأصناف المسجّلة في $_minDays أيام شراء مختلفة على الأقل.',
                      style: TextStyle(
                          color: pal.textMuted, fontSize: 11, height: 1.6)),
                ],
              ),
            ),
    );
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: TextStyle(
                color: pal.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700)),
      );

  Widget _note(String t) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(t,
            style: TextStyle(
                color: pal.textSecondary, fontSize: 12, height: 1.7)),
      );

  Widget _card(Offer o, DateTime today) {
    final start = _day(o.start);
    final end = _day(o.end);
    final upcoming = start.isAfter(today);
    final String when;
    if (upcoming) {
      final d = start.difference(today).inDays;
      when = d == 1 ? 'يبدأ غداً' : 'يبدأ بعد $d أيام';
    } else {
      final d = end.difference(today).inDays;
      when = d == 0
          ? 'ينتهي اليوم'
          : (d == 1 ? 'ينتهي غداً' : 'ينتهي بعد $d أيام');
    }
    final urgent = !upcoming && end.difference(today).inDays <= 1;
    final (cmp, cmpColor) = _compare(o);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openSheet(existing: o),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: urgent
                  ? pal.warning.withOpacity(0.5)
                  : (pal.isLight
                      ? pal.divider
                      : Colors.white.withOpacity(0.05))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(o.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: pal.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14)),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: pal.primaryBlue.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(o.store,
                            style: TextStyle(
                                color: pal.primaryBlue,
                                fontSize: 10,
                                fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                  if ((o.note ?? '').trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(o.note!,
                          style:
                              TextStyle(color: pal.textMuted, fontSize: 11)),
                    ),
                  const SizedBox(height: 4),
                  Text('من ${_dm(start)} إلى ${_dm(end)} · $when',
                      style: TextStyle(
                          color: urgent ? pal.warning : pal.textSecondary,
                          fontSize: 11)),
                  const SizedBox(height: 4),
                  Text(cmp,
                      style: TextStyle(
                          color: cmpColor, fontSize: 11, height: 1.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_fmt(o.price),
                    style: TextStyle(
                        color: pal.primaryPink,
                        fontWeight: FontWeight.w800,
                        fontSize: 18)),
                IconButton(
                  tooltip: 'حذف',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 18, color: pal.textMuted),
                  onPressed: () => _delete(o),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// نافذة إضافة/تعديل عرض.
class _OfferSheet extends StatefulWidget {
  final AppPalette pal;
  final OfferService svc;
  final ItemService itemSvc;
  final List<String> stores;
  final Offer? existing;
  const _OfferSheet({
    required this.pal,
    required this.svc,
    required this.itemSvc,
    required this.stores,
    required this.existing,
  });

  @override
  State<_OfferSheet> createState() => _OfferSheetState();
}

class _OfferSheetState extends State<_OfferSheet> {
  final _store = TextEditingController();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _note = TextEditingController();
  late DateTime _start;
  late DateTime _end;
  Timer? _timer;
  List<ItemSuggestion> _sugg = [];
  String? _error;
  bool _saving = false;

  AppPalette get pal => widget.pal;
  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _store.text = e.store;
      _name.text = e.name;
      _price.text = _fmt(e.price);
      _note.text = e.note ?? '';
      _start = _day(e.start);
      _end = _day(e.end);
    } else {
      _start = _day(DateTime.now());
      _end = _start.add(const Duration(days: 6));
      if (widget.stores.isNotEmpty) _store.text = widget.stores.first;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _store.dispose();
    _name.dispose();
    _price.dispose();
    _note.dispose();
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

  Future<void> _pick(bool isStart) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _start : _end,
      firstDate: DateTime(now.year, now.month, now.day - 30),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _start = _day(picked);
        if (_end.isBefore(_start)) _end = _start;
      } else {
        _end = _day(picked);
      }
    });
  }

  void _setDuration(int days) =>
      setState(() => _end = _start.add(Duration(days: days - 1)));

  Future<void> _save() async {
    final store = _store.text.trim();
    final name = _name.text.trim();
    final price = _parseNum(_price.text);
    if (store.isEmpty) {
      setState(() => _error = 'اكتب اسم المتجر');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم الصنف');
      return;
    }
    if (price == null || price <= 0) {
      setState(() => _error = 'اكتب سعر العرض');
      return;
    }
    if (_end.isBefore(_start)) {
      setState(() => _error = 'تاريخ الانتهاء قبل تاريخ البدء');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final note = _note.text.trim();
    final offer = Offer(
      id: widget.existing?.id,
      store: store,
      name: name,
      price: price,
      startDate: DateHelper.toDbDate(_start),
      endDate: DateHelper.toDbDate(_end),
      note: note.isEmpty ? null : note,
    );
    if (_isEdit) {
      await widget.svc.update(offer);
    } else {
      await widget.svc.add(offer);
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Widget _dateBox(String label, DateTime d, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          child: InputDecorator(
            decoration: InputDecoration(
                labelText: label,
                prefixIcon: const Icon(Icons.calendar_today, size: 18)),
            child: Text(_dm(d), style: TextStyle(color: pal.textPrimary)),
          ),
        ),
      );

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
            Text(_isEdit ? 'تعديل العرض' : 'إضافة عرض',
                style: TextStyle(
                    color: pal.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            TextField(
              controller: _store,
              decoration: const InputDecoration(
                  hintText: 'المتجر (مثل: كازيون)',
                  prefixIcon: Icon(Icons.storefront_outlined)),
            ),
            if (widget.stores.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final s in widget.stores)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        onPressed: () => setState(() => _store.text = s),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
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
                        label: Text(s.name,
                            style: const TextStyle(fontSize: 12)),
                        onPressed: () => setState(() {
                          _name.text = s.name;
                          _sugg = [];
                        }),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _price,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: 'سعر العرض'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                  hintText: 'ملاحظة (اختياري): العبوة، الشرط...'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _dateBox('من', _start, () => _pick(true)),
                const SizedBox(width: 10),
                _dateBox('إلى', _end, () => _pick(false)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                    label: const Text('3 أيام'),
                    onPressed: () => _setDuration(3)),
                ActionChip(
                    label: const Text('أسبوع'),
                    onPressed: () => _setDuration(7)),
                ActionChip(
                    label: const Text('أسبوعان'),
                    onPressed: () => _setDuration(14)),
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
                child: Text(_isEdit ? 'حفظ التعديلات' : 'حفظ العرض'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
