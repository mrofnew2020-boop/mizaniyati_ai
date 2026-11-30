import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense.dart';
import '../models/wallet.dart';

/// وضع محفظة واحدة في يوم معيّن.
class WalletDayEntry {
  final Wallet wallet;
  final double opening; // آخر رصيد معروف قبل اليوم (0 إن لم يوجد)
  final double closing; // آخر رصيد معروف حتى نهاية اليوم (0 إن لم يوجد)
  final bool hasRecord; // هل سُجّل لها أي رصيد حتى هذا اليوم؟
  final bool recordedToday; // هل سُجّل رصيدها في اليوم نفسه؟

  const WalletDayEntry({
    required this.wallet,
    required this.opening,
    required this.closing,
    required this.hasRecord,
    required this.recordedToday,
  });

  /// الرصيد مرحّل من يوم سابق (لم يُسجَّل اليوم).
  bool get carried => hasRecord && !recordedToday;
}

/// ملخص يوم واحد: المسحوب والمنصرف وأرصدة المحافظ والفرق غير المفسَّر.
class WalletDaySummary {
  final DateTime day;
  final double withdrawn;
  final double spent;
  final List<WalletDayEntry> wallets;
  final List<Expense> expenses;
  final Map<int, Map<int, double>> balancesByExpense; // expenseId -> walletId -> رصيد
  final List<WalletBalanceEntry> balanceEntries; // أرصدة مسجَّلة يدوياً لهذا اليوم

  const WalletDaySummary({
    required this.day,
    required this.withdrawn,
    required this.spent,
    required this.wallets,
    required this.expenses,
    required this.balancesByExpense,
    required this.balanceEntries,
  });

  double get openingTotal =>
      WalletService.round2(wallets.fold(0.0, (s, w) => s + w.opening));
  double get closingTotal =>
      WalletService.round2(wallets.fold(0.0, (s, w) => s + w.closing));

  /// المتوقع في المحافظ = باقي أمس + مسحوب اليوم − منصرف اليوم
  double get expectedTotal =>
      WalletService.round2(openingTotal + withdrawn - spent);

  /// الفرق غير المفسَّر = المتوقع − الفعلي المسجَّل.
  /// موجب: منصرف غير مسجَّل أو نقص. سالب: زيادة غير مسجَّلة.
  double get difference => WalletService.round2(expectedTotal - closingTotal);

  bool get anyRecordedToday => wallets.any((w) => w.recordedToday);
}

class _Snap {
  final double balance;
  final String date;
  const _Snap(this.balance, this.date);
}

class WalletService {
  final _db = DatabaseHelper.instance;

  static double round2(double v) => (v * 100).round() / 100;

  Future<List<Wallet>> getWallets() async {
    final db = await _db.database;
    final rows = await db.query('wallets', orderBy: 'sort_order ASC, id ASC');
    return rows.map(Wallet.fromMap).toList();
  }

  Future<void> renameWallet(int id, String name) async {
    final db = await _db.database;
    await db.update('wallets', {'name': name},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<int, double>> getBalancesForExpense(int expenseId) async {
    final db = await _db.database;
    final rows = await db.query('expense_wallet_balances',
        where: 'expense_id = ?', whereArgs: [expenseId]);
    return {
      for (final r in rows)
        r['wallet_id'] as int: (r['balance'] as num).toDouble(),
    };
  }

  /// يستبدل أرصدة المحافظ المسجّلة لعملية معيّنة بالقيم الجديدة.
  Future<void> saveBalances(int expenseId, Map<int, double> balances) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('expense_wallet_balances',
          where: 'expense_id = ?', whereArgs: [expenseId]);
      for (final e in balances.entries) {
        await txn.insert('expense_wallet_balances', {
          'expense_id': expenseId,
          'wallet_id': e.key,
          'balance': e.value,
        });
      }
    });
  }

  /// يسجّل أرصدة محافظ يدوياً دون مصروف.
  /// isOpening = true: رصيد بداية [day] (يُحفظ بتاريخ اليوم السابق فيُحسب كباقي أمس).
  /// isOpening = false: رصيد الآن / نهاية [day].
  /// تسجيل محفظة نفسها في اليوم والنوع نفسيهما يستبدل التسجيل السابق.
  Future<void> saveBalanceEntries({
    required DateTime day,
    required bool isOpening,
    required Map<int, double> balances,
  }) async {
    final db = await _db.database;
    final entryDay = DateHelper.toDbDate(day);
    final effective = isOpening
        ? DateHelper.toDbDate(DateTime(day.year, day.month, day.day - 1))
        : entryDay;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      for (final e in balances.entries) {
        await txn.delete('wallet_balance_entries',
            where: 'wallet_id = ? AND entry_day = ? AND is_opening = ?',
            whereArgs: [e.key, entryDay, isOpening ? 1 : 0]);
        await txn.insert('wallet_balance_entries', {
          'wallet_id': e.key,
          'date': effective,
          'entry_day': entryDay,
          'is_opening': isOpening ? 1 : 0,
          'balance': e.value,
          'created_at': now,
        });
      }
    });
  }

  Future<void> deleteBalanceEntry(int id) async {
    final db = await _db.database;
    await db.delete('wallet_balance_entries',
        where: 'id = ?', whereArgs: [id]);
  }

  // آخر رصيد مسجّل للمحفظة حتى تاريخ معيّن (شاملاً أو غير شامل)،
  // من أرصدة المصروفات ومن الأرصدة اليدوية معاً.
  Future<_Snap?> _latest(int walletId, String date,
      {required bool inclusive}) async {
    final db = await _db.database;
    final op = inclusive ? '<=' : '<';
    final rows = await db.rawQuery(
      'SELECT balance, date FROM ('
      'SELECT b.balance AS balance, e.date AS date, e.created_at AS created_at, '
      'e.id AS rid, 0 AS src '
      'FROM expense_wallet_balances b JOIN expenses e ON e.id = b.expense_id '
      'WHERE b.wallet_id = ? AND e.date $op ? '
      'UNION ALL '
      'SELECT balance, date, created_at, id AS rid, 1 AS src '
      'FROM wallet_balance_entries WHERE wallet_id = ? AND date $op ?'
      ') ORDER BY date DESC, created_at DESC, src DESC, rid DESC LIMIT 1',
      [walletId, date, walletId, date],
    );
    if (rows.isEmpty) return null;
    return _Snap(
        (rows.first['balance'] as num).toDouble(), rows.first['date'] as String);
  }

  Future<WalletDaySummary> daySummary(DateTime day) async {
    final db = await _db.database;
    final d = DateHelper.toDbDate(day);

    final expRows = await db.query('expenses',
        where: 'date = ?', whereArgs: [d], orderBy: 'created_at DESC');
    final expenses = expRows.map(Expense.fromMap).toList();

    double spent = 0;
    double withdrawn = 0;
    for (final e in expenses) {
      spent += e.amount;
      withdrawn += e.cashWithdrawn ?? 0;
    }

    final wallets = await getWallets();
    final entries = <WalletDayEntry>[];
    for (final w in wallets) {
      final before = await _latest(w.id!, d, inclusive: false);
      final upTo = await _latest(w.id!, d, inclusive: true);
      entries.add(WalletDayEntry(
        wallet: w,
        opening: before?.balance ?? 0,
        closing: upTo?.balance ?? 0,
        hasRecord: upTo != null,
        recordedToday: upTo != null && upTo.date == d,
      ));
    }

    final byExpense = <int, Map<int, double>>{};
    final ids = expenses.where((e) => e.id != null).map((e) => e.id!).toList();
    if (ids.isNotEmpty) {
      final marks = List.filled(ids.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT expense_id, wallet_id, balance FROM expense_wallet_balances '
        'WHERE expense_id IN ($marks)',
        ids,
      );
      for (final r in rows) {
        final eid = r['expense_id'] as int;
        byExpense.putIfAbsent(eid, () => {})[r['wallet_id'] as int] =
            (r['balance'] as num).toDouble();
      }
    }

    final manualRows = await db.query('wallet_balance_entries',
        where: 'entry_day = ?',
        whereArgs: [d],
        orderBy: 'is_opening DESC, created_at ASC');
    final manual = manualRows.map(WalletBalanceEntry.fromMap).toList();

    return WalletDaySummary(
      day: day,
      withdrawn: round2(withdrawn),
      spent: round2(spent),
      wallets: entries,
      expenses: expenses,
      balancesByExpense: byExpense,
      balanceEntries: manual,
    );
  }
}
