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
