import 'package:sqflite/sqflite.dart';

import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense.dart';
import '../models/income_entry.dart';
import '../models/inventory.dart';
import 'wallet_service.dart';

/// المتوقع لحساب واحد (محفظة). expected = null إن لم توجد نقطة بداية.
class AccountExpect {
  final int? walletId;
  final String title;
  final double? expected;
  const AccountExpect({this.walletId, required this.title, required this.expected});
}

/// الفروق الثلاثة. null = لا نقطة بداية لهذا الحساب (هذا الجرد يصير نقطة بدايته).
class SplitDiffs {
  final double? home;
  final double? wallets;
  final double? bank;
  const SplitDiffs({this.home, this.wallets, this.bank});
}

/// المتوقع لكل حساب من الثلاثة، وتنبيه المصروفات بلا مصدر.
class SplitCalc {
  final double? expectedHome;
  final List<AccountExpect> wallets;
  final double? expectedBank;
  final int unspecifiedCount;
  final double unspecifiedTotal;

  const SplitCalc({
    required this.expectedHome,
    required this.wallets,
    required this.expectedBank,
    required this.unspecifiedCount,
    required this.unspecifiedTotal,
  });

  double? get expectedWallets {
    double sum = 0;
    var any = false;
    for (final w in wallets) {
      if (w.expected != null) {
        sum += w.expected!;
        any = true;
      }
    }
    return any ? InventoryService.round2(sum) : null;
  }

  SplitDiffs diffs({
    required double home,
    required Map<int, double> walletActuals,
    required double bank,
  }) {
    double? w;
    for (final x in wallets) {
      final e = x.expected;
      if (e == null || x.walletId == null) continue;
      w = (w ?? 0) + ((walletActuals[x.walletId!] ?? 0) - e);
    }
    return SplitDiffs(
      home: expectedHome == null
          ? null
          : InventoryService.round2(home - expectedHome!),
      wallets: w == null ? null : InventoryService.round2(w),
      bank: expectedBank == null
          ? null
          : InventoryService.round2(bank - expectedBank!),
    );
  }
}

/// أرقام الجرد المحسوبة ليوم معيّن.
class InventoryCalc {
  final double incomeTotal; // كل الدخل حتى نهاية يوم الجرد (شامل)
  final double expenseBefore; // كل المصروف قبل يوم الجرد
  final double expenseToday; // مصروف يوم الجرد نفسه
  final double prevAdjustments; // مجموع زيادات/عجز الجرود السابقة
  final SplitCalc split;

  const InventoryCalc({
    required this.incomeTotal,
    required this.expenseBefore,
    required this.expenseToday,
    required this.prevAdjustments,
    required this.split,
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
      split: await _split(day),
    );
  }

  // ===== المتوقع لكل حساب =====

  Future<SplitCalc> _split(DateTime day) async {
    final db = await _db.database;
    final d = DateHelper.toDbDate(day);
    final before =
        DateHelper.toDbDate(DateTime(day.year, day.month, day.day - 1));

    // كاش المنزل والمحافظ: من شاشة النقدية (رصيد سابق + حركات اليوم)
    final sum = await WalletService().daySummary(day);
    final wallets = [
      for (final a in sum.wallets)
        AccountExpect(
          walletId: a.wallet!.id,
          title: a.title,
          expected: a.hasBase ? a.closing : null,
        ),
    ];
    final home = sum.cash.hasBase ? sum.cash.closing : null;
    final bank = await _expectedBank(db, d, before);

    // مصروفات بلا مصدر دفع منذ آخر نقطة بداية (تؤثر على الفرق الكلي فقط)
    final cashCp = await _latestCpDate(db, 'cash', before);
    final bankCp = await _latestCpDate(db, 'bank', before);
    String? since;
    if (cashCp != null && bankCp != null) {
      since = cashCp.compareTo(bankCp) < 0 ? cashCp : bankCp;
    } else {
      since = cashCp ?? bankCp;
    }
    var cnt = 0;
    var tot = 0.0;
    if (since != null) {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS cnt, SUM(amount) AS total FROM expenses '
        "WHERE date > ? AND date <= ? AND (pay_source IS NULL OR "
        "(pay_source = 'wallet' AND pay_wallet_id IS NULL))",
        [since, d],
      );
      cnt = (r.first['cnt'] as int?) ?? 0;
      tot = (r.first['total'] as num?)?.toDouble() ?? 0;
    }

    return SplitCalc(
      expectedHome: home,
      wallets: wallets,
      expectedBank: bank,
      unspecifiedCount: cnt,
      unspecifiedTotal: round2(tot),
    );
  }

  Future<String?> _latestCpDate(Database db, String kind, String upTo) async {
    final r = await db.query('balance_checkpoints',
        columns: ['date'],
        where: 'account_kind = ? AND date <= ?',
        whereArgs: [kind, upTo],
        orderBy: 'date DESC, id DESC',
        limit: 1);
    return r.isEmpty ? null : r.first['date'] as String;
  }

  /// متوقع البنك = آخر رصيد بنك محفوظ + الدخل للبنك − المصروف من البنك
  /// ± تحويلات البنك. null إن لم يوجد جرد سابق (لا نقطة بداية).
  Future<double?> _expectedBank(Database db, String d, String before) async {
    final r = await db.query('balance_checkpoints',
        where: "account_kind = 'bank' AND date <= ?",
        whereArgs: [before],
        orderBy: 'date DESC, id DESC',
        limit: 1);
    if (r.isEmpty) return null;
    final cpDate = r.first['date'] as String;
    final base = (r.first['balance'] as num).toDouble();
    final args = [cpDate, d];
    final income = await _sum(
        'SELECT SUM(amount) AS total FROM income_entries '
        "WHERE (dest IS NULL OR dest = 'bank') AND date > ? AND date <= ?",
        args);
    final spent = await _sum(
        "SELECT SUM(amount) AS total FROM expenses "
        "WHERE pay_source = 'bank' AND date > ? AND date <= ?",
        args);
    final out = await _sum(
        "SELECT SUM(amount) AS total FROM cash_transfers "
        "WHERE from_kind = 'bank' AND date > ? AND date <= ?",
        args);
    final inn = await _sum(
        "SELECT SUM(amount) AS total FROM cash_transfers "
        "WHERE to_kind = 'bank' AND date > ? AND date <= ?",
        args);
    return round2(base + income + inn - spent - out);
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
  // كل جرد يحفظ نقاط بداية جديدة: كاش المنزل، كل محفظة، والبنك.
  Future<int> save({
    required DateTime day,
    required double homeCash,
    required Map<int, double> walletActuals,
    required double bank,
    String? reason,
  }) async {
    final db = await _db.database;
    final calc = await calculate(day);
    final walletsTotal =
        round2(walletActuals.values.fold(0.0, (s, v) => s + v));
    final cash = round2(homeCash + walletsTotal);
    final actual = round2(cash + bank);
    final expected = calc.expected;
    final diffs = calc.split
        .diffs(home: homeCash, walletActuals: walletActuals, bank: bank);
    final trimmed = reason?.trim();
    final d = DateHelper.toDbDate(day);
    final inv = Inventory(
      inventoryDate: d,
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
      homeCash: homeCash,
      walletsTotal: walletsTotal,
      homeDiff: diffs.home,
      walletsDiff: diffs.wallets,
      bankDiff: diffs.bank,
      hasSplit: true,
    );
    return db.transaction<int>((txn) async {
      final id = await txn.insert('inventories', inv.toMap());
      final now = DateTime.now().toIso8601String();
      Future<void> cp(String kind, int? walletId, double balance) async {
        await txn.insert('balance_checkpoints', {
          'account_kind': kind,
          'wallet_id': walletId,
          'date': d,
          'balance': balance,
          'created_at': now,
          'inventory_id': id,
        });
      }

      await cp('cash', null, homeCash);
      for (final e in walletActuals.entries) {
        await cp('wallet', e.key, e.value);
      }
      await cp('bank', null, bank);
      return id;
    });
  }

  Future<List<Inventory>> getAll() async {
    final db = await _db.database;
    final rows = await db.query('inventories', orderBy: 'created_at DESC');
    return rows.map(Inventory.fromMap).toList();
  }

  /// حذف الجرد يحذف معه نقاط البداية التي أنشأها.
  Future<void> delete(int id) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('balance_checkpoints',
          where: 'inventory_id = ?', whereArgs: [id]);
      await txn.delete('inventories', where: 'id = ?', whereArgs: [id]);
    });
  }
}
