import 'package:sqflite/sqflite.dart';

import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense_item.dart';

/// عرض على صنف في متجر (من تاريخ إلى تاريخ).
class Offer {
  final int? id;
  final String store;
  final String name;
  final String nameKey;
  final double price; // سعر العرض
  final String startDate; // yyyy-MM-dd
  final String endDate; // yyyy-MM-dd
  final String? note; // مثل: عبوة 1 كجم

  Offer({
    this.id,
    required this.store,
    required this.name,
    String? nameKey,
    required this.price,
    required this.startDate,
    required this.endDate,
    this.note,
  }) : nameKey = nameKey ?? ExpenseItem.normalizeName(name);

  DateTime get start => DateTime.parse(startDate);
  DateTime get end => DateTime.parse(endDate);

  Map<String, dynamic> toMap() => {
        'store': store,
        'name': name,
        'name_key': nameKey,
        'price': price,
        'start_date': startDate,
        'end_date': endDate,
        'note': note,
        'created_at': DateTime.now().toIso8601String(),
      };

  factory Offer.fromMap(Map<String, dynamic> m) => Offer(
        id: m['id'] as int?,
        store: m['store'] as String,
        name: m['name'] as String,
        nameKey: m['name_key'] as String?,
        price: (m['price'] as num).toDouble(),
        startDate: m['start_date'] as String,
        endDate: m['end_date'] as String,
        note: m['note'] as String?,
      );
}

/// العروض. الجدول يُنشأ عند أول استخدام دون تغيير إصدار قاعدة البيانات.
class OfferService {
  final _db = DatabaseHelper.instance;
  static bool _ready = false;

  static Future<void> ensureTable(DatabaseExecutor db) async {
    if (db is Database && _ready) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS offers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        store TEXT NOT NULL,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        price REAL NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_offers_end ON offers(end_date)');
    if (db is Database) _ready = true;
  }

  /// العروض الجارية والقادمة (ما انتهى لا يظهر).
  Future<List<Offer>> current() async {
    final db = await _db.database;
    await ensureTable(db);
    final today = DateHelper.toDbDate(DateTime.now());
    final rows = await db.query('offers',
        where: 'end_date >= ?',
        whereArgs: [today],
        orderBy: 'start_date ASC, end_date ASC, id ASC');
    return rows.map(Offer.fromMap).toList();
  }

  /// آخر المتاجر المستخدمة (لاقتراحها عند الإدخال).
  Future<List<String>> recentStores({int limit = 6}) async {
    final db = await _db.database;
    await ensureTable(db);
    final rows = await db.rawQuery(
        'SELECT store, MAX(id) AS last_id FROM offers GROUP BY store '
        'ORDER BY last_id DESC LIMIT ?',
        [limit]);
    return rows.map((r) => r['store'] as String).toList();
  }

  Future<void> add(Offer o) async {
    final db = await _db.database;
    await ensureTable(db);
    await db.insert('offers', o.toMap());
  }

  Future<void> update(Offer o) async {
    if (o.id == null) return;
    final db = await _db.database;
    await ensureTable(db);
    await db.update(
      'offers',
      {
        'store': o.store,
        'name': o.name,
        'name_key': o.nameKey,
        'price': o.price,
        'start_date': o.startDate,
        'end_date': o.endDate,
        'note': o.note,
      },
      where: 'id = ?',
      whereArgs: [o.id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _db.database;
    await ensureTable(db);
    await db.delete('offers', where: 'id = ?', whereArgs: [id]);
  }

  /// يحذف العروض المنتهية منذ أكثر من [days] يوماً (تنظيف هادئ).
  Future<void> purgeExpired({int days = 30}) async {
    final db = await _db.database;
    await ensureTable(db);
    final cutoff =
        DateHelper.toDbDate(DateTime.now().subtract(Duration(days: days)));
    await db.delete('offers', where: 'end_date < ?', whereArgs: [cutoff]);
  }

  /// كل الصفوف (للنسخة الاحتياطية).
  Future<List<Map<String, Object?>>> allRows() async {
    final db = await _db.database;
    await ensureTable(db);
    return db.query('offers');
  }
}
