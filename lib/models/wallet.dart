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

/// رصيد محفظة مسجَّل يدوياً (بدون مصروف).
class WalletBalanceEntry {
  final int id;
  final int walletId;
  final String date; // تاريخ اللقطة الفعلي
  final String entryDay; // اليوم المعروض وقت التسجيل
  final bool isOpening; // رصيد بداية اليوم؟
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
