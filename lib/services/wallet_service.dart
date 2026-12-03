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
