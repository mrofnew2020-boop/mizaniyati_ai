import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense.dart';
import '../models/income_entry.dart';
import '../models/inventory.dart';

/// أرقام الجرد المحسوبة ليوم معيّن.
class InventoryCalc {
  final double incomeTotal; // كل الدخل حتى نهاية يوم الجرد (شامل)
  final double expenseBefore; // كل المصروف قبل يوم الجرد
  final double expenseToday; // مصروف يوم الجرد نفسه
  final double prevAdjustments; // مجموع زيادات/عجز الجرود السابقة

  const InventoryCalc({
    required this.incomeTotal,
    required this.expenseBefore,
    required this.expenseToday,
    required this.prevAdjustments,
  });

  double get expected =>
      InventoryService.round2(
          incomeTotal - expenseBefore - expenseToday + prevAdjustments);
}

class InventoryService {
  final _db = DatabaseHelper.instance;

  static double round2(double v) => (v * 100).round() / 100;

  Future<double> _sum(String sql, List<Object?> args) async {
    final db = await _db.database;
    final r = await db.rawQuery(sql, args);
    return (r.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<InventoryCalc> calculate(DateTime day) async {
    final d = DateHelper.toDbDate(day);
    final income = await _sum(
        'SELECT SUM(amount) AS total FROM income_entries WHERE date <= ?', [d]);
    final before = await _sum(
        'SELECT SUM(amount) AS total FROM expenses WHERE date < ?', [d]);
    final today = await _sum(
        'SELECT SUM(amount) AS total FROM expenses WHERE date = ?', [d]);
    final adjustments = await _sum(
        'SELECT SUM(difference) AS total FROM inventories WHERE inventory_date < ?',
        [d]);
    return InventoryCalc(
      incomeTotal: income,
      expenseBefore: before,
      expenseToday: today,
      prevAdjustments: adjustments,
    );
  }

  // ===== التفاصيل (بلا حد أقصى للعدد) =====
  Future<List<IncomeEntry>> incomeUntil(DateTime day) async {
    final db = await _db.database;
    final rows = await db.query(
      'income_entries',
      where: 'date <= ?',
      whereArgs: [DateHelper.toDbDate(day)],
      orderBy: 'date DESC, created_at DESC',
    );
    return rows.map(IncomeEntry.fromMap).toList();
  }

  Future<List<Expense>> expensesBefore(DateTime day) async {
    final db = await _db.database;
    final rows = await db.query(
      'expenses',
      where: 'date < ?',
      whereArgs: [DateHelper.toDbDate(day)],
      orderBy: 'date DESC, created_at DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  Future<List<Expense>> expensesOn(DateTime day) async {
    final db = await _db.database;
    final rows = await db.query(
      'expenses',
      where: 'date = ?',
      whereArgs: [DateHelper.toDbDate(day)],
      orderBy: 'created_at DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  // ===== تسجيل الجرد =====
  Future<int> save({
    required DateTime day,
    required double cash,
    required double bank,
    String? reason,
  }) async {
    final db = await _db.database;
    final calc = await calculate(day);
    final actual = round2(cash + bank);
    final expected = calc.expected;
    final trimmed = reason?.trim();
    final inv = Inventory(
      inventoryDate: DateHelper.toDbDate(day),
      incomeTotal: calc.incomeTotal,
      expenseBefore: calc.expenseBefore,
      expenseToday: calc.expenseToday,
      prevAdjustments: calc.prevAdjustments,
      expectedBalance: expected,
      cash: cash,
      bank: bank,
      actualBalance: actual,
      difference: round2(actual - expected),
      reason: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
      createdAt: DateTime.now().toIso8601String(),
    );
    return db.insert('inventories', inv.toMap());
  }

  Future<List<Inventory>> getAll() async {
    final db = await _db.database;
    final rows = await db.query('inventories', orderBy: 'created_at DESC');
    return rows.map(Inventory.fromMap).toList();
  }

  Future<void> delete(int id) async {
    final db = await _db.database;
    await db.delete('inventories', where: 'id = ?', whereArgs: [id]);
  }
}
