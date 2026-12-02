class AccountKind {
  AccountKind._();
  static const cash = 'cash';
  static const wallet = 'wallet';
  static const bank = 'bank';
}

class Wallet {
  final int? id;
  final String name;
  final int sortOrder;

  const Wallet({this.id, required this.name, this.sortOrder = 0});

  Map<String, dynamic> toMap() {
    final m = <String, dynamic>{'name': name, 'sort_order': sortOrder};
    if (id != null) m['id'] = id;
    return m;
  }

  factory Wallet.fromMap(Map<String, dynamic> map) => Wallet(
        id: map['id'] as int?,
        name: map['name'] as String,
        sortOrder: (map['sort_order'] as int?) ?? 0,
      );
}

/// (قديم) رصيد محفظة مسجَّل يدوياً. بقي للتوافق مع البيانات الموجودة.
class WalletBalanceEntry {
  final int id;
  final int walletId;
  final String date;
  final String entryDay;
  final bool isOpening;
  final double balance;
  final String createdAt;

  const WalletBalanceEntry({
    required this.id,
    required this.walletId,
    required this.date,
    required this.entryDay,
    required this.isOpening,
    required this.balance,
    required this.createdAt,
  });

  factory WalletBalanceEntry.fromMap(Map<String, dynamic> map) =>
      WalletBalanceEntry(
        id: map['id'] as int,
        walletId: map['wallet_id'] as int,
        date: map['date'] as String,
        entryDay: map['entry_day'] as String,
        isOpening: (map['is_opening'] as int? ?? 0) == 1,
        balance: (map['balance'] as num).toDouble(),
        createdAt: map['created_at'] as String,
      );
}

/// تحويل بين الحسابات: بنك ← كاش، كاش ← محفظة، محفظة ← كاش.
class CashTransfer {
  final int id;
  final String date;
  final String fromKind;
  final int? fromWalletId;
  final String toKind;
  final int? toWalletId;
  final double amount;
  final String? note;
  final String createdAt;

  const CashTransfer({
    required this.id,
    required this.date,
    required this.fromKind,
    required this.fromWalletId,
    required this.toKind,
    required this.toWalletId,
    required this.amount,
    required this.note,
    required this.createdAt,
  });

  factory CashTransfer.fromMap(Map<String, dynamic> m) => CashTransfer(
        id: m['id'] as int,
        date: m['date'] as String,
        fromKind: m['from_kind'] as String,
        fromWalletId: m['from_wallet_id'] as int?,
        toKind: m['to_kind'] as String,
        toWalletId: m['to_wallet_id'] as int?,
        amount: (m['amount'] as num).toDouble(),
        note: m['note'] as String?,
        createdAt: m['created_at'] as String,
      );
}

/// مصدر دفع (يُستخدم لاقتراح المصدر وقراءته).
class PayChoice {
  final String? source;
  final int? walletId;
  const PayChoice(this.source, this.walletId);
}
