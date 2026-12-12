/// صنف داخل مصروف واحد (تفصيل اختياري لفاتورة بقالة مثلاً).
class ExpenseItem {
  final int? id;
  final int? expenseId;
  final String name;

  /// اسم مطبَّع للبحث والتجميع (يوحّد جبنة/جبنه، ويزيل التشكيل والمسافات الزائدة).
  final String nameKey;
  final double? qty; // اختياري
  final String? unit; // اختياري (كيلو، علبة، ...)
  final double amount;

  /// null = لا معلومة، true = من سلة التسوق، false = اشتُري خارج قائمة السلة.
  final bool? planned;

  ExpenseItem({
    this.id,
    this.expenseId,
    required this.name,
    String? nameKey,
    this.qty,
    this.unit,
    required this.amount,
    this.planned,
  }) : nameKey = nameKey ?? normalizeName(name);

  static String normalizeName(String s) {
    var t = s.trim();
    t = t.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), ''); // تشكيل وتطويل
    t = t
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
    t = t.replaceAll(RegExp(r'\s+'), ' ');
    return t.toLowerCase();
  }

  Map<String, dynamic> toMap(int expenseId) => {
        'expense_id': expenseId,
        'name': name,
        'name_key': nameKey,
        'qty': qty,
        'unit': unit,
        'amount': amount,
        'planned': planned == null ? null : (planned! ? 1 : 0),
      };

  factory ExpenseItem.fromMap(Map<String, dynamic> m) => ExpenseItem(
        id: m['id'] as int?,
        expenseId: m['expense_id'] as int?,
        name: m['name'] as String,
        nameKey: m['name_key'] as String?,
        qty: (m['qty'] as num?)?.toDouble(),
        unit: m['unit'] as String?,
        amount: (m['amount'] as num).toDouble(),
        planned: m['planned'] == null ? null : (m['planned'] as num).toInt() == 1,
      );
}
