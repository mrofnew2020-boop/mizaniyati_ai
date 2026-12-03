class Inventory {
  final int? id;
  final String inventoryDate; // yyyy-MM-dd
  final double incomeTotal;
  final double expenseBefore;
  final double expenseToday;
  final double prevAdjustments;
  final double expectedBalance;
  final double cash; // كاش المنزل + المحافظ
  final double bank;
  final double actualBalance;
  final double difference; // موجب = زيادة، سالب = عجز
  final String? reason;
  final String createdAt; // تاريخ ووقت تسجيل الجرد

  // التفصيل (null في الجرود القديمة)
  final double? homeCash; // كاش المنزل الفعلي
  final double? walletsTotal; // مجموع المحافظ الفعلي
  final double? homeDiff; // فرق كاش المنزل (null = لا نقطة بداية)
  final double? walletsDiff;
  final double? bankDiff;
  final bool hasSplit;

  const Inventory({
    this.id,
    required this.inventoryDate,
    required this.incomeTotal,
    required this.expenseBefore,
    required this.expenseToday,
    required this.prevAdjustments,
    required this.expectedBalance,
    required this.cash,
    required this.bank,
    required this.actualBalance,
    required this.difference,
    this.reason,
    required this.createdAt,
    this.homeCash,
    this.walletsTotal,
    this.homeDiff,
    this.walletsDiff,
    this.bankDiff,
    this.hasSplit = false,
  });

  Map<String, dynamic> toMap() {
    final m = <String, dynamic>{
      'inventory_date': inventoryDate,
      'income_total': incomeTotal,
      'expense_before': expenseBefore,
      'expense_today': expenseToday,
      'prev_adjustments': prevAdjustments,
      'expected_balance': expectedBalance,
      'cash': cash,
      'bank': bank,
      'actual_balance': actualBalance,
      'difference': difference,
      'reason': reason,
      'created_at': createdAt,
      'home_cash': homeCash,
      'wallets_total': walletsTotal,
      'home_diff': homeDiff,
      'wallets_diff': walletsDiff,
      'bank_diff': bankDiff,
      'has_split': hasSplit ? 1 : 0,
    };
    if (id != null) m['id'] = id;
    return m;
  }

  factory Inventory.fromMap(Map<String, dynamic> map) => Inventory(
        id: map['id'] as int?,
        inventoryDate: map['inventory_date'] as String,
        incomeTotal: (map['income_total'] as num).toDouble(),
        expenseBefore: (map['expense_before'] as num).toDouble(),
        expenseToday: (map['expense_today'] as num).toDouble(),
        prevAdjustments: (map['prev_adjustments'] as num).toDouble(),
        expectedBalance: (map['expected_balance'] as num).toDouble(),
        cash: (map['cash'] as num).toDouble(),
        bank: (map['bank'] as num).toDouble(),
        actualBalance: (map['actual_balance'] as num).toDouble(),
        difference: (map['difference'] as num).toDouble(),
        reason: map['reason'] as String?,
        createdAt: map['created_at'] as String,
        homeCash: (map['home_cash'] as num?)?.toDouble(),
        walletsTotal: (map['wallets_total'] as num?)?.toDouble(),
        homeDiff: (map['home_diff'] as num?)?.toDouble(),
        walletsDiff: (map['wallets_diff'] as num?)?.toDouble(),
        bankDiff: (map['bank_diff'] as num?)?.toDouble(),
        hasSplit: (map['has_split'] as int? ?? 0) == 1,
      );
}
