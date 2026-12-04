import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense.dart';
import '../models/wallet.dart';

/// وضع حساب واحد (كاش المنزل أو محفظة) في يوم معيّن.
class AccountDay {
  final String kind; // AccountKind.cash أو AccountKind.wallet
  final Wallet? wallet;
  final bool hasBase; // هل أُدخل رصيد سابق (نقطة بداية)؟
  final double opening;
  final double transfersIn;
  final double transfersOut;
  final double spent;
  final List<Expense> expenses;

  const AccountDay({
    required this.kind,
    required this.wallet,
    required this.hasBase,
    required this.opening,
    required this.transfersIn,
    required this.transfersOut,
    required this.spent,
    required this.expenses,
  });

  String get title => wallet?.name ?? 'كاش المنزل';

  /// الباقي = السابق + الوارد − الصادر − المصروفات
  double get closing => WalletService.round2(
      opening + transfersIn - transfersOut - spent);

  bool get negative => closing < -0.005;

  /// المتاح اليوم = رصيد أول اليوم + ما أُضيف اليوم
  double get available => WalletService.round2(opening + transfersIn);

  /// المنصرف = المصروفات + المحوَّل للخارج
  double get outflow => WalletService.round2(spent + transfersOut);

  /// هل يحتاج المستخدم لتسجيل رصيد أول اليوم؟
  /// (لا رصيد مرحَّل من نهاية أمس ولا رصيد مضاف اليوم)
  bool get needsOpening =>
      !hasBase || (opening <= 0.005 && transfersIn <= 0.005);
}

class CashDaySummary {
  final DateTime day;
  final AccountDay cash;
  final List<AccountDay> wallets;
  final List<Expense> expenses;
  final List<CashTransfer> transfers;

  const CashDaySummary({
    required this.day,
    required this.cash,
    required this.wallets,
    required this.expenses,
    required this.transfers,
  });

  double _sumBy(bool Function(Expense) test) => WalletService.round2(
      expenses.where(test).fold(0.0, (s, e) => s + e.amount));

  List<Expense> get unspecified =>
      expenses.where((e) => !e.hasSource).toList();
  double get unspecifiedTotal => _sumBy((e) => !e.hasSource);
  double get spentCash => _sumBy((e) => e.paySource == PaySource.cash);
  double get spentWallets =>
      _sumBy((e) => e.paySource == PaySource.wallet && e.hasSource);
  double get spentBank => _sumBy((e) => e.paySource == PaySource.bank);

  /// المسحوب بالطريقة القديمة (للعلم فقط)
  double get legacyWithdrawn => WalletService.round2(
      expenses.fold(0.0, (s, e) => s + (e.cashWithdrawn ?? 0)));
}

class _Net {
  final double inn;
  final double out;
  final double spent;
  const _Net(this.inn, this.out, this.spent);
}

class _Cp {
  final double balance;
  final String date;
  const _Cp(this.balance, this.date);
}

class WalletService {
  final _db = DatabaseHelper.instance;

  static const _beginning = '0000-01-01';

  static double round2(double v) => (v * 100).round() / 100;

  static String _dbDay(DateTime d) => DateHelper.toDbDate(d);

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

  // ===== الحسابات =====

  Future<double> _sum(Database db, String sql, List<Object?> args) async {
    final r = await db.rawQuery(sql, args);
    return (r.first['t'] as num?)?.toDouble() ?? 0;
  }

  /// صافي حركة حساب في الفترة (after، upTo] بالتواريخ كنص yyyy-MM-dd.
  Future<_Net> _net(Database db, String kind, int? walletId, String after,
      String upTo) async {
    if (kind == AccountKind.cash) {
      final inn = await _sum(
          db,
          "SELECT SUM(amount) AS t FROM cash_transfers "
          "WHERE to_kind = 'cash' AND date > ? AND date <= ?",
          [after, upTo]);
      // الدخل الموجَّه إلى الكاش يدخل ضمن وارد كاش المنزل
      final incomeCash = await _sum(
          db,
          "SELECT SUM(amount) AS t FROM income_entries "
          "WHERE dest = 'cash' AND date > ? AND date <= ?",
          [after, upTo]);
      final out = await _sum(
          db,
          "SELECT SUM(amount) AS t FROM cash_transfers "
          "WHERE from_kind = 'cash' AND date > ? AND date <= ?",
          [after, upTo]);
      final spent = await _sum(
          db,
          "SELECT SUM(amount) AS t FROM expenses "
          "WHERE pay_source = 'cash' AND date > ? AND date <= ?",
          [after, upTo]);
      return _Net(inn + incomeCash, out, spent);
    }
    final inn = await _sum(
        db,
        "SELECT SUM(amount) AS t FROM cash_transfers "
        "WHERE to_kind = 'wallet' AND to_wallet_id = ? AND date > ? AND date <= ?",
        [walletId, after, upTo]);
    final out = await _sum(
        db,
        "SELECT SUM(amount) AS t FROM cash_transfers "
        "WHERE from_kind = 'wallet' AND from_wallet_id = ? AND date > ? AND date <= ?",
        [walletId, after, upTo]);
    final spent = await _sum(
        db,
        "SELECT SUM(amount) AS t FROM expenses "
        "WHERE pay_source = 'wallet' AND pay_wallet_id = ? AND date > ? AND date <= ?",
        [walletId, after, upTo]);
    return _Net(inn, out, spent);
  }

  /// آخر نقطة بداية للحساب بتاريخ ≤ upTo (رصيده في نهاية ذلك اليوم).
  Future<_Cp?> _checkpoint(
      Database db, String kind, int? walletId, String upTo) async {
    final rows = walletId == null
        ? await db.query('balance_checkpoints',
            where: 'account_kind = ? AND wallet_id IS NULL AND date <= ?',
            whereArgs: [kind, upTo],
            orderBy: 'date DESC, id DESC',
            limit: 1)
        : await db.query('balance_checkpoints',
            where: 'account_kind = ? AND wallet_id = ? AND date <= ?',
            whereArgs: [kind, walletId, upTo],
            orderBy: 'date DESC, id DESC',
            limit: 1);
    if (rows.isEmpty) return null;
    return _Cp((rows.first['balance'] as num).toDouble(),
        rows.first['date'] as String);
  }

  Future<AccountDay> _account(Database db, String kind, Wallet? wallet,
      String day, String before, List<Expense> dayExpenses) async {
    final wid = wallet?.id;
    final cp = await _checkpoint(db, kind, wid, before);
    final pre = await _net(db, kind, wid, cp?.date ?? _beginning, before);
    final opening =
        round2((cp?.balance ?? 0) + pre.inn - pre.out - pre.spent);
    final today = await _net(db, kind, wid, before, day);
    final mine = dayExpenses.where((e) {
      if (kind == AccountKind.cash) return e.paySource == PaySource.cash;
      return e.paySource == PaySource.wallet && e.payWalletId == wid;
    }).toList();
    return AccountDay(
      kind: kind,
      wallet: wallet,
      hasBase: cp != null,
      opening: opening,
      transfersIn: round2(today.inn),
      transfersOut: round2(today.out),
      spent: round2(today.spent),
      expenses: mine,
    );
  }

  Future<CashDaySummary> daySummary(DateTime day) async {
    final db = await _db.database;
    final d = _dbDay(day);
    final before = _dbDay(DateTime(day.year, day.month, day.day - 1));

    final expRows = await db.query('expenses',
        where: 'date = ?', whereArgs: [d], orderBy: 'created_at DESC');
    final expenses = expRows.map(Expense.fromMap).toList();

    final cash =
        await _account(db, AccountKind.cash, null, d, before, expenses);
    final wallets = <AccountDay>[];
    for (final w in await getWallets()) {
      wallets.add(
          await _account(db, AccountKind.wallet, w, d, before, expenses));
    }

    final trRows = await db.query('cash_transfers',
        where: 'date = ?', whereArgs: [d], orderBy: 'id ASC');

    return CashDaySummary(
      day: day,
      cash: cash,
      wallets: wallets,
      expenses: expenses,
      transfers: trRows.map(CashTransfer.fromMap).toList(),
    );
  }

  // ===== محفظة المسجّل =====

  /// وضع محفظة واحدة في يوم معيّن (لشاشة المسجّل). null إن لم تعد المحفظة موجودة.
  Future<AccountDay?> accountForWallet(DateTime day, int walletId) async {
    final db = await _db.database;
    final rows = await db.query('wallets',
        where: 'id = ?', whereArgs: [walletId], limit: 1);
    if (rows.isEmpty) return null;
    final d = _dbDay(day);
    final before = _dbDay(DateTime(day.year, day.month, day.day - 1));
    final expRows = await db.query('expenses',
        where: 'date = ?', whereArgs: [d], orderBy: 'created_at DESC');
    final expenses = expRows.map(Expense.fromMap).toList();
    return _account(
        db, AccountKind.wallet, Wallet.fromMap(rows.first), d, before, expenses);
  }

  /// مجموع ما صُرف كاش في اليوم.
  Future<double> cashSpentOn(DateTime day) async {
    final db = await _db.database;
    final v = await _sum(
        db,
        "SELECT SUM(amount) AS t FROM expenses "
        "WHERE pay_source = 'cash' AND date = ?",
        [_dbDay(day)]);
    return round2(v);
  }

  /// يضيف رصيداً للمحفظة من الكاش أو من محفظة أخرى.
  /// [asOpening] = true: رصيد أول اليوم لمحفظة بلا رصيد سابق؛ تُنشأ لها
  /// نقطة بداية صفرية أمس ثم يُسجَّل الرصيد كوارد اليوم.
  Future<void> fundWallet({
    required DateTime day,
    required int walletId,
    required double amount,
    required String fromKind, // AccountKind.cash أو AccountKind.wallet
    int? fromWalletId,
    bool asOpening = false,
  }) async {
    final db = await _db.database;
    if (asOpening) {
      final before = _dbDay(DateTime(day.year, day.month, day.day - 1));
      final cp = await _checkpoint(db, AccountKind.wallet, walletId, before);
      if (cp == null) {
        await setOpeningBalance(
            day: day,
            kind: AccountKind.wallet,
            walletId: walletId,
            balance: 0);
      }
    }
    await addTransfer(
      day: day,
      fromKind: fromKind,
      fromWalletId: fromKind == AccountKind.wallet ? fromWalletId : null,
      toKind: AccountKind.wallet,
      toWalletId: walletId,
      amount: amount,
      note: asOpening ? 'رصيد أول اليوم' : 'إضافة رصيد',
    );
  }

  // ===== تبادل قائمة المحافظ (المدير ← المسجّل) =====

  /// ملف JSON بأسماء المحافظ فقط (بدون أي أرصدة).
  Future<File> exportWalletList() async {
    final wallets = await getWallets();
    final payload = {
      'app': 'MizaniyatiAI',
      'type': 'wallet_list',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'wallets': [
        for (final w in wallets)
          {'id': w.id, 'name': w.name, 'sortOrder': w.sortOrder},
      ],
    };
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/mizaniyati_wallets.json');
    await file
        .writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return file;
  }

  /// يستورد القائمة: يحدّث الأسماء بنفس أرقام المحافظ ويضيف الجديد،
  /// ويحذف المحافظ المحلية غير الموجودة بالقائمة إن لم يكن عليها أي حركة.
  /// يرجع عدد المحافظ المستوردة، أو null إن لم يكن الملف قائمة محافظ صالحة.
  Future<int?> importWalletList(String path) async {
    try {
      final decoded = jsonDecode(await File(path).readAsString());
      if (decoded is! Map || decoded['type'] != 'wallet_list') return null;
      final list = decoded['wallets'];
      if (list is! List || list.isEmpty) return null;

      final db = await _db.database;
      final ids = <int>{};
      await db.transaction((txn) async {
        for (final item in list) {
          if (item is! Map) continue;
          final id = (item['id'] as num?)?.toInt();
          final name = (item['name'] as String?)?.trim();
          if (id == null || name == null || name.isEmpty) continue;
          final sort = (item['sortOrder'] as num?)?.toInt() ?? 0;
          final updated = await txn.update(
              'wallets', {'name': name, 'sort_order': sort},
              where: 'id = ?', whereArgs: [id]);
          if (updated == 0) {
            await txn.insert(
                'wallets', {'id': id, 'name': name, 'sort_order': sort});
          }
          ids.add(id);
        }
        if (ids.isEmpty) return;
        final local = await txn.query('wallets', columns: ['id']);
        for (final r in local) {
          final lid = r['id'] as int;
          if (ids.contains(lid)) continue;
          final used = Sqflite.firstIntValue(await txn.rawQuery(
                  'SELECT '
                  '(SELECT COUNT(*) FROM expenses WHERE pay_wallet_id = ?) + '
                  '(SELECT COUNT(*) FROM cash_transfers '
                  ' WHERE from_wallet_id = ? OR to_wallet_id = ?) + '
                  '(SELECT COUNT(*) FROM balance_checkpoints WHERE wallet_id = ?)',
                  [lid, lid, lid, lid])) ??
              0;
          if (used == 0) {
            await txn.delete('wallets', where: 'id = ?', whereArgs: [lid]);
          }
        }
      });
      return ids.isEmpty ? null : ids.length;
    } catch (_) {
      return null;
    }
  }

  // ===== الرصيد السابق (نقطة بداية) =====

  /// يضبط رصيد الحساب في نهاية اليوم السابق لـ [day] فيصير هو «الرصيد السابق».
  Future<void> setOpeningBalance({
    required DateTime day,
    required String kind,
    int? walletId,
    required double balance,
  }) async {
    final db = await _db.database;
    final cpDate = _dbDay(DateTime(day.year, day.month, day.day - 1));
    await db.transaction((txn) async {
      if (walletId == null) {
        await txn.delete('balance_checkpoints',
            where: 'account_kind = ? AND wallet_id IS NULL AND date = ?',
            whereArgs: [kind, cpDate]);
      } else {
        await txn.delete('balance_checkpoints',
            where: 'account_kind = ? AND wallet_id = ? AND date = ?',
            whereArgs: [kind, walletId, cpDate]);
      }
      await txn.insert('balance_checkpoints', {
        'account_kind': kind,
        'wallet_id': walletId,
        'date': cpDate,
        'balance': balance,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  // ===== التحويلات =====

  Future<void> addTransfer({
    required DateTime day,
    required String fromKind,
    int? fromWalletId,
    required String toKind,
    int? toWalletId,
    required double amount,
    String? note,
  }) async {
    final db = await _db.database;
    await db.insert('cash_transfers', {
      'date': _dbDay(day),
      'from_kind': fromKind,
      'from_wallet_id': fromWalletId,
      'to_kind': toKind,
      'to_wallet_id': toWalletId,
      'amount': amount,
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deleteTransfer(int id) async {
    final db = await _db.database;
    await db.delete('cash_transfers', where: 'id = ?', whereArgs: [id]);
  }

  /// تعديل تحويل موجود (يبقى تاريخه كما هو).
  Future<void> updateTransfer({
    required int id,
    required String fromKind,
    int? fromWalletId,
    required String toKind,
    int? toWalletId,
    required double amount,
    String? note,
  }) async {
    final db = await _db.database;
    await db.update(
      'cash_transfers',
      {
        'from_kind': fromKind,
        'from_wallet_id': fromWalletId,
        'to_kind': toKind,
        'to_wallet_id': toWalletId,
        'amount': amount,
        'note': note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// الأرصدة المضافة إلى محفظة في يوم معيّن (الوارد فقط).
  Future<List<CashTransfer>> walletFundingOn(DateTime day, int walletId) async {
    final db = await _db.database;
    final rows = await db.query(
      'cash_transfers',
      where: "to_kind = 'wallet' AND to_wallet_id = ? AND date = ?",
      whereArgs: [walletId, _dbDay(day)],
      orderBy: 'id ASC',
    );
    return rows.map(CashTransfer.fromMap).toList();
  }

  // ===== مصدر دفع المصروف =====

  Future<void> setExpenseSource(
      int expenseId, String? source, int? walletId) async {
    final db = await _db.database;
    await db.update(
      'expenses',
      {
        'pay_source': source,
        'pay_wallet_id': source == PaySource.wallet ? walletId : null,
      },
      where: 'id = ?',
      whereArgs: [expenseId],
    );
  }

  /// يجعل كل مصروفات اليوم غير المحددة المصدر «بنك». يرجع عددها.
  Future<int> allUnspecifiedToBank(DateTime day) async {
    final db = await _db.database;
    return db.rawUpdate(
      "UPDATE expenses SET pay_source = 'bank', pay_wallet_id = NULL "
      "WHERE date = ? AND (pay_source IS NULL OR "
      "(pay_source = 'wallet' AND pay_wallet_id IS NULL))",
      [_dbDay(day)],
    );
  }

  Future<PayChoice?> getExpenseSource(int expenseId) async {
    final db = await _db.database;
    final rows = await db.query('expenses',
        columns: ['pay_source', 'pay_wallet_id'],
        where: 'id = ?',
        whereArgs: [expenseId],
        limit: 1);
    if (rows.isEmpty) return null;
    return PayChoice(
        rows.first['pay_source'] as String?, rows.first['pay_wallet_id'] as int?);
  }

  /// آخر مصدر دفع استُخدم لهذا التصنيف (لاقتراحه تلقائياً).
  Future<PayChoice?> lastSourceForCategory(int categoryId) async {
    final db = await _db.database;
    final rows = await db.query('expenses',
        columns: ['pay_source', 'pay_wallet_id'],
        where: 'category_id = ? AND pay_source IS NOT NULL',
        whereArgs: [categoryId],
        orderBy: 'date DESC, created_at DESC',
        limit: 1);
    if (rows.isEmpty) return null;
    return PayChoice(
        rows.first['pay_source'] as String?, rows.first['pay_wallet_id'] as int?);
  }
}
