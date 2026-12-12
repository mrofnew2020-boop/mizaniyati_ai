import 'package:sqflite/sqflite.dart';

import '../core/db/database_helper.dart';
import '../models/expense_item.dart';
import 'item_service.dart';

/// بند في سلة التسوق.
class BasketItem {
  final int? id;
  final String name;
  final String nameKey;
  final double amount; // السعر المقدَّر (0 = بلا سعر)
  final double? qty;
  final String? unit;
  final bool checked; // اشتريته

  BasketItem({
    this.id,
    required this.name,
    String? nameKey,
    this.amount = 0,
    this.qty,
    this.unit,
    this.checked = false,
  }) : nameKey = nameKey ?? ExpenseItem.normalizeName(name);

  BasketItem copyWith({double? amount, double? qty, String? unit, bool? checked}) =>
      BasketItem(
        id: id,
        name: name,
        nameKey: nameKey,
        amount: amount ?? this.amount,
        qty: qty ?? this.qty,
        unit: unit ?? this.unit,
        checked: checked ?? this.checked,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'name_key': nameKey,
        'est_amount': amount,
        'qty': qty,
        'unit': unit,
        'checked': checked ? 1 : 0,
        'added_at': DateTime.now().toIso8601String(),
      };

  factory BasketItem.fromMap(Map<String, dynamic> m) => BasketItem(
        id: m['id'] as int?,
        name: m['name'] as String,
        nameKey: m['name_key'] as String?,
        amount: (m['est_amount'] as num?)?.toDouble() ?? 0,
        qty: (m['qty'] as num?)?.toDouble(),
        unit: m['unit'] as String?,
        checked: (m['checked'] as num?)?.toInt() == 1,
      );
}

/// صنف مقترح للشراء بحسب وتيرة شرائك.
class DueItem {
  final CatalogItem item;
  final int daysSince; // الأيام منذ آخر شراء
  final double gap; // متوسط الفاصل بين مشترياته
  final bool dueNow; // بلغ 80% من الفاصل فعلاً (وإلا فهو «قريباً»)
  const DueItem({
    required this.item,
    required this.daysSince,
    required this.gap,
    required this.dueNow,
  });
}

/// سلة التسوق. الجدول يُنشأ عند أول استخدام دون تغيير إصدار قاعدة البيانات.
class BasketService {
  final _db = DatabaseHelper.instance;
  static bool _ready = false;

  /// أقل عدد أيام شراء مختلفة قبل اقتراح صنف (عيّنة أصغر = لا اقتراح).
  static const int minPurchaseDays = 3;

  /// يُعد الصنف مستحقاً عند بلوغ هذه النسبة من متوسط الفاصل بين مشترياته.
  static const double dueRatio = 0.8;

  static Future<void> ensureTable(DatabaseExecutor db) async {
    if (db is Database && _ready) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS basket_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        est_amount REAL NOT NULL DEFAULT 0,
        qty REAL,
        unit TEXT,
        checked INTEGER NOT NULL DEFAULT 0,
        added_at TEXT NOT NULL
      )
    ''');
    if (db is Database) _ready = true;
  }

  Future<List<BasketItem>> items() async {
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.query('basket_items', orderBy: 'checked ASC, id ASC');
    return rows.map(BasketItem.fromMap).toList();
  }

  /// يضيف بنداً. يرجع false إن كان الصنف موجوداً في السلة أصلاً.
  Future<bool> add(BasketItem it) async {
    final db = await _db.database;
    await ensureTable(db);
    final exists = await db.query('basket_items',
        where: 'name_key = ?', whereArgs: [it.nameKey], limit: 1);
    if (exists.isNotEmpty) return false;
    await db.insert('basket_items', it.toMap());
    return true;
  }

  Future<void> update(BasketItem it) async {
    if (it.id == null) return;
    final db = await _db.database;
    await ensureTable(db);
    await db.update(
      'basket_items',
      {'est_amount': it.amount, 'qty': it.qty, 'unit': it.unit},
      where: 'id = ?',
      whereArgs: [it.id],
    );
  }

  Future<void> setChecked(int id, bool v) async {
    final db = await _db.database;
    await ensureTable(db);
    await db.update('basket_items', {'checked': v ? 1 : 0},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> remove(int id) async {
    final db = await _db.database;
    await ensureTable(db);
    await db.delete('basket_items', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> removeChecked() async {
    final db = await _db.database;
    await ensureTable(db);
    await db.delete('basket_items', where: 'checked = 1');
  }

  /// يحذف البنود التي مفاتيح أسمائها في [keys] (بعد تسجيلها كمصروف).
  Future<void> removeByKeys(Set<String> keys) async {
    if (keys.isEmpty) return;
    final db = await _db.database;
    await ensureTable(db);
    for (final k in keys) {
      await db.delete('basket_items', where: 'name_key = ?', whereArgs: [k]);
    }
  }

  Future<void> clear() async {
    final db = await _db.database;
    await ensureTable(db);
    await db.delete('basket_items');
  }

  /// كل الصفوف (للنسخة الاحتياطية).
  Future<List<Map<String, Object?>>> allRows() async {
    final db = await _db.database;
    await ensureTable(db);
    return db.query('basket_items');
  }

  /// الأصناف المستحقة للشراء: التي يبلغ فيها (الأيام منذ آخر شراء + مدى التوقع)
  /// نسبة [dueRatio] من متوسط الفاصل بين مشترياتها. لا يُقترح صنف قلّت مشترياته
  /// ولا صنف موجود في السلة.
  static List<DueItem> due(
    List<CatalogItem> catalog,
    Set<String> inBasketKeys,
    int horizonDays,
    DateTime today,
  ) {
    final t = DateTime(today.year, today.month, today.day);
    final out = <DueItem>[];
    for (final c in catalog) {
      if (inBasketKeys.contains(c.nameKey)) continue;
      final gap = c.avgGapDays;
      if (c.purchaseDays < minPurchaseDays || gap == null || gap < 1) continue;
      final last = DateTime.tryParse(c.lastDate);
      if (last == null) continue;
      final since = t
          .difference(DateTime(last.year, last.month, last.day))
          .inDays;
      if (since < 0) continue;

      final threshold = gap * dueRatio;
      final dueNow = since >= threshold;
      final dueWithinHorizon = since + horizonDays >= threshold;
      if (!dueWithinHorizon) continue;

      out.add(DueItem(
        item: c,
        daysSince: since,
        gap: gap,
        dueNow: dueNow,
      ));
    }

    out.sort((a, b) {
      if (a.dueNow != b.dueNow) return a.dueNow ? -1 : 1;
      final aRemaining = a.gap * dueRatio - a.daysSince;
      final bRemaining = b.gap * dueRatio - b.daysSince;
      return aRemaining.compareTo(bRemaining);
    });
    return out;
  }
