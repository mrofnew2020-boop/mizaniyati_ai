import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../core/utils/uuid_gen.dart';
import '../models/expense.dart';

class ExpenseService {
  final _db = DatabaseHelper.instance;

  Future<int> addExpense({
    required int categoryId,
    required String categoryName,
    required double amount,
    required DateTime date,
    String? note,
    String? memberName,
    double? cashWithdrawn,
  }) async {
    final db = await _db.database;
    final now = DateTime.now().toIso8601String();
    return db.insert('expenses', {
      'category_id': categoryId,
      'category_name_snapshot': categoryName,
      'amount': amount,
      'date': DateHelper.toDbDate(date),
      'note': note,
      'uuid': UuidGen.generate(),
      'member_name': memberName,
      'created_at': now,
      'modified_at': null,
      'cash_withdrawn': cashWithdrawn,
    });
  }

  Future<void> updateExpense(Expense e) async {
    final db = await _db.database;
    final map = e.toMap();
    map['modified_at'] = DateTime.now().toIso8601String();
    await db.update('expenses', map, where: 'id = ?', whereArgs: [e.id]);
  }

  Future<void> deleteExpense(int id) async {
    final db = await _db.database;
    await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Expense>> getExpensesBetween(
      DateTime start, DateTime end, {int? categoryId, int limit = 200}) async {
    final db = await _db.database;
    final where = StringBuffer('date >= ? AND date <= ?');
    final args = <dynamic>[DateHelper.toDbDate(start), DateHelper.toDbDate(end)];
    if (categoryId != null) {
      where.write(' AND category_id = ?');
      args.add(categoryId);
    }
    final rows = await db.query(
      'expenses',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'date DESC, created_at DESC',
      limit: limit,
    );
    return rows.map(Expense.fromMap).toList();
  }

  /// يقترح تصنيفاً لملاحظة مكتوبة: التصنيف الأكثر استخداماً مع مصروفات
  /// سابقة احتوت ملاحظاتها النص المكتوب. يرجع null إذا لم يجد.
  Future<int?> suggestCategoryId(String note) async {
    final n = note.trim();
    if (n.length < 2) return null;
    final db = await _db.database;
    final rows = await db.rawQuery(
      'SELECT e.category_id AS cid FROM expenses e '
      'JOIN expense_categories c ON c.id = e.category_id '
      'WHERE c.is_archived = 0 AND e.note IS NOT NULL AND instr(e.note, ?) > 0 '
      'GROUP BY e.category_id ORDER BY COUNT(*) DESC, MAX(e.date) DESC LIMIT 1',
      [n],
    );
    if (rows.isEmpty) return null;
    return rows.first['cid'] as int?;
  }

  /// أكثر المبالغ استخداماً في تصنيف معيّن (للمبالغ السريعة).
  Future<List<double>> frequentAmounts(int categoryId, {int limit = 4}) async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      'SELECT amount FROM expenses WHERE category_id = ? '
      'GROUP BY amount ORDER BY COUNT(*) DESC, MAX(date) DESC LIMIT ?',
      [categoryId, limit],
    );
    return rows.map((r) => (r['amount'] as num).toDouble()).toList();
  }
}

class CapStatus {
  final bool exceeded;
  final double cap;
  final double currentTotal;
  final double ratio;

  const CapStatus({
    required this.exceeded,
    required this.cap,
    required this.currentTotal,
    required this.ratio,
  });
}
