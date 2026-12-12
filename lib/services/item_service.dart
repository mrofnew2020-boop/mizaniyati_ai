import 'package:sqflite/sqflite.dart';

import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense_item.dart';

/// اقتراح صنف من مشتريات سابقة (آخر سعر وآخر كمية).
class ItemSuggestion {
  final String name;
  final double lastAmount;
  final double? lastQty;
  final String? lastUnit;
  final String lastDate;
  final int count;
  const ItemSuggestion({
    required this.name,
    required this.lastAmount,
    required this.lastQty,
    required this.lastUnit,
    required this.lastDate,
    required this.count,
  });
}

/// صنف في دفتر الأصناف (مجمَّع بمفتاحه المطبَّع) مع إحصاءاته.
class CatalogItem {
  final String name; // آخر كتابة للاسم
  final String nameKey;
  final int count; // عدد مرات تسجيله
  final int purchaseDays; // عدد الأيام المختلفة التي اشتُري فيها
  final double lastAmount;
  final double avgAmount;
  final double totalSpent;
  final String lastDate;
  final double? avgGapDays; // متوسط الفاصل بين يومي شراء (null إن قلّت البيانات)
  final double? lastQty;
  final String? lastUnit;
  const CatalogItem({
    required this.name,
    required this.nameKey,
    required this.count,
    required this.purchaseDays,
    required this.lastAmount,
    required this.avgAmount,
    required this.totalSpent,
    required this.lastDate,
    required this.avgGapDays,
    required this.lastQty,
    required this.lastUnit,
  });
}

/// عملية شراء واحدة لصنف (لتاريخ الأسعار).
class ItemPurchase {
  final String date;
  final double amount;
  final double? qty;
  final String? unit;
  const ItemPurchase({
    required this.date,
    required this.amount,
    required this.qty,
    required this.unit,
  });
}

/// نسبة ما اشتريته من قائمة السلة مقابل ما اشتريته خارجها (آخر فترة).
class PlannedStats {
  final double plannedAmount;
  final double outAmount;
  final int plannedCount;
  final int outCount;
  const PlannedStats({
    required this.plannedAmount,
    required this.outAmount,
    required this.plannedCount,
    required this.outCount,
  });
  int get totalCount => plannedCount + outCount;
  double get totalAmount => plannedAmount + outAmount;
  double get outShare => totalAmount > 0 ? outAmount / totalAmount : 0;
}

/// أصناف المصروفات. الجدول يُنشأ عند أول استخدام (CREATE TABLE IF NOT EXISTS)
/// دون تغيير إصدار قاعدة البيانات، فلا ترقية ولا مخاطرة على البيانات الحالية.
class ItemService {
  final _db = DatabaseHelper.instance;
  static bool _ready = false;

  static Future<void> ensureTable(DatabaseExecutor db) async {
    if (db is Database && _ready) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        expense_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        qty REAL,
        unit TEXT,
        amount REAL NOT NULL,
        planned INTEGER,
        FOREIGN KEY (expense_id) REFERENCES expenses(id) ON DELETE CASCADE
      )
    ''');
    // ترقية الجدول الموجود: عمود planned (null/1/0) أُضيف لاحقاً
    final cols = await db.rawQuery('PRAGMA table_info(expense_items)');
    if (!cols.any((c) => c['name'] == 'planned')) {
      await db.execute('ALTER TABLE expense_items ADD COLUMN planned INTEGER');
    }
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_items_expense ON expense_items(expense_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_items_key ON expense_items(name_key)');
    if (db is Database) _ready = true;
  }

  Future<List<ExpenseItem>> itemsOf(int expenseId) async {
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.query('expense_items',
        where: 'expense_id = ?', whereArgs: [expenseId], orderBy: 'id ASC');
    return rows.map(ExpenseItem.fromMap).toList();
  }

  /// يستبدل أصناف مصروف بالقائمة المعطاة (قائمة فارغة = حذف كل أصنافه).
  Future<void> replaceItems(int expenseId, List<ExpenseItem> items) async {
    final db = await _db.database;
    await ensureTable(db);
    await db.transaction((txn) async {
      await txn.delete('expense_items',
          where: 'expense_id = ?', whereArgs: [expenseId]);
      for (final it in items) {
        if (it.name.trim().isEmpty || it.amount <= 0) continue;
        await txn.insert('expense_items', it.toMap(expenseId));
      }
    });
  }

  /// اقتراحات من مشتريات سابقة تطابق ما يُكتب (الأحدث أولاً، والبادئ بالنص أولاً).
  Future<List<ItemSuggestion>> suggest(String query, {int limit = 5}) async {
    final key = ExpenseItem.normalizeName(query);
    if (key.length < 2) return [];
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.rawQuery(
      'SELECT i.name AS name, i.name_key AS name_key, i.amount AS amount, '
      'i.qty AS qty, i.unit AS unit, e.date AS date '
      'FROM expense_items i JOIN expenses e ON e.id = i.expense_id '
      'WHERE i.name_key LIKE ? ORDER BY e.date DESC, i.id DESC LIMIT 300',
      ['%$key%'],
    );
    final latest = <String, Map<String, Object?>>{};
    final counts = <String, int>{};
    for (final r in rows) {
      final k = r['name_key'] as String;
      latest.putIfAbsent(k, () => r);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    final keys = latest.keys.toList()
      ..sort((a, b) {
        final pa = a.startsWith(key) ? 0 : 1;
        final pb = b.startsWith(key) ? 0 : 1;
        if (pa != pb) return pa.compareTo(pb);
        return (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      });
    return keys.take(limit).map((k) {
      final r = latest[k]!;
      return ItemSuggestion(
        name: r['name'] as String,
        lastAmount: (r['amount'] as num).toDouble(),
        lastQty: (r['qty'] as num?)?.toDouble(),
        lastUnit: r['unit'] as String?,
        lastDate: r['date'] as String,
        count: counts[k] ?? 1,
      );
    }).toList();
  }

  /// دفتر الأصناف: كل صنف مجمَّعاً بمفتاحه المطبَّع مع إحصاءاته (يُحسب من نفس البيانات).
  Future<List<CatalogItem>> catalog() async {
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.rawQuery(
      'SELECT i.name_key AS k, i.name AS name, i.amount AS amount, '
      'i.qty AS qty, i.unit AS unit, e.date AS date '
      'FROM expense_items i JOIN expenses e ON e.id = i.expense_id '
      'ORDER BY e.date DESC, i.id DESC',
    );
    final groups = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      groups.putIfAbsent(r['k'] as String, () => []).add(r);
    }
    final out = <CatalogItem>[];
    groups.forEach((k, list) {
      final first = list.first; // الأحدث
      double sum = 0;
      final days = <DateTime>{};
      for (final r in list) {
        sum += (r['amount'] as num).toDouble();
        final d = DateTime.tryParse(r['date'] as String);
        if (d != null) days.add(DateTime.utc(d.year, d.month, d.day));
      }
      double? gap;
      if (days.length >= 2) {
        final sorted = days.toList()..sort();
        gap = sorted.last.difference(sorted.first).inDays / (sorted.length - 1);
      }
      out.add(CatalogItem(
        name: first['name'] as String,
        nameKey: k,
        count: list.length,
        purchaseDays: days.length,
        lastAmount: (first['amount'] as num).toDouble(),
        avgAmount: sum / list.length,
        totalSpent: sum,
        lastDate: first['date'] as String,
        avgGapDays: gap,
        lastQty: (first['qty'] as num?)?.toDouble(),
        lastUnit: first['unit'] as String?,
      ));
    });
    return out;
  }

  /// تاريخ مشتريات صنف (الأحدث أولاً).
  Future<List<ItemPurchase>> history(String nameKey) async {
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.rawQuery(
      'SELECT i.amount AS amount, i.qty AS qty, i.unit AS unit, e.date AS date '
      'FROM expense_items i JOIN expenses e ON e.id = i.expense_id '
      'WHERE i.name_key = ? ORDER BY e.date DESC, i.id DESC',
      [nameKey],
    );
    return rows
        .map((r) => ItemPurchase(
              date: r['date'] as String,
              amount: (r['amount'] as num).toDouble(),
              qty: (r['qty'] as num?)?.toDouble(),
              unit: r['unit'] as String?,
            ))
        .toList();
  }

  /// إحصاء المشتريات من القائمة وخارجها خلال آخر [days] يوماً
  /// (تُحتسب فقط أصناف المصروفات المسجّلة عبر «انتهيت» من السلة).
  Future<PlannedStats> plannedStats({int days = 30}) async {
    final db = await _db.database;
    await ensureTable(db);
    final since =
        DateHelper.toDbDate(DateTime.now().subtract(Duration(days: days)));
    final rows = await db.rawQuery(
      'SELECT i.planned AS planned, SUM(i.amount) AS total, COUNT(*) AS n '
      'FROM expense_items i JOIN expenses e ON e.id = i.expense_id '
      'WHERE i.planned IS NOT NULL AND e.date >= ? GROUP BY i.planned',
      [since],
    );
    double pAmt = 0, oAmt = 0;
    int pN = 0, oN = 0;
    for (final r in rows) {
      final total = (r['total'] as num?)?.toDouble() ?? 0;
      final n = (r['n'] as num?)?.toInt() ?? 0;
      if ((r['planned'] as num).toInt() == 1) {
        pAmt = total;
        pN = n;
      } else {
        oAmt = total;
        oN = n;
      }
    }
    return PlannedStats(
        plannedAmount: pAmt, outAmount: oAmt, plannedCount: pN, outCount: oN);
  }

  /// كل الصفوف (للنسخة الاحتياطية).
  Future<List<Map<String, Object?>>> allRows() async {
    final db = await _db.database;
    await ensureTable(db);
    return db.query('expense_items');
  }
}
