enum TxType {
  expense,
  income,
  save,
  withdraw,

  /// Pindah uang antar sumber milik sendiri.
  move;

  bool get usesPot => this == save || this == withdraw;
}

/// Satu baris struk. [price] total baris itu, sudah dikali jumlahnya.
class Item {
  const Item({required this.name, required this.price, required this.category});

  factory Item.fromJson(Map<String, Object?> j) =>
      Item(name: j['name'] as String, price: j['price'] as int, category: j['category'] as String);

  final String name;
  final int price;
  final String category;

  Item copyWith({String? name, int? price, String? category}) =>
      Item(name: name ?? this.name, price: price ?? this.price, category: category ?? this.category);

  Map<String, Object?> toJson() => {'name': name, 'price': price, 'category': category};
}

/// Hasil baca AI, belum tentu benar.
class ParsedTx {
  const ParsedTx({
    required this.type,
    required this.name,
    required this.amount,
    required this.date,
    this.category,
    this.typedCategory,
    this.payment,
    this.moveTo,
    this.pot,
    this.unsure = false,
    this.items = const [],
  });

  final TxType type;
  final String name;
  final int amount;
  final String date;

  /// Tebakan AI.
  final String? category;

  /// Kata kategori yang diketik user sendiri.
  final String? typedCategory;
  final String? payment;
  final String? moveTo;
  final String? pot;
  final bool unsure;
  final List<Item> items;
}

/// Catatan yang disimpan atau sedang dicek user.
class Tx {
  const Tx({
    required this.type,
    required this.name,
    required this.amount,
    required this.date,
    this.category,
    this.categoryCorrected = false,
    this.payment,
    this.moveTo,
    this.pot,
    this.items = const [],
  });

  factory Tx.fromJson(Map<String, Object?> j) => Tx(
    type: TxType.values.byName(j['type'] as String),
    name: j['name'] as String,
    amount: j['amount'] as int,
    date: j['date'] as String,
    category: j['category'] as String?,
    categoryCorrected: j['categoryCorrected'] as bool,
    payment: j['payment'] as String?,
    moveTo: j['moveTo'] as String?,
    pot: j['pot'] as String?,
    items: [for (final i in j['items'] as List) Item.fromJson(i as Map<String, Object?>)],
  );

  final TxType type;
  final String name;
  final int amount;
  final String date;
  final String? category;

  /// User mengganti kategorinya sendiri, jadi diingat untuk nama yang sama.
  final bool categoryCorrected;

  /// Sumber uangnya: asal untuk uang keluar, tujuan untuk uang masuk.
  final String? payment;

  /// Tujuan [TxType.move], yang asalnya ada di [payment].
  final String? moveTo;
  final String? pot;
  final List<Item> items;

  String get title => type == TxType.move ? '${payment ?? '?'} → ${moveTo ?? '?'}' : name;

  Tx copyWith({
    TxType? type,
    String? name,
    int? amount,
    String? date,
    String? Function()? category,
    bool? categoryCorrected,
    String? Function()? payment,
    String? Function()? moveTo,
    String? Function()? pot,
    List<Item>? items,
  }) => Tx(
    type: type ?? this.type,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    date: date ?? this.date,
    category: category == null ? this.category : category(),
    categoryCorrected: categoryCorrected ?? this.categoryCorrected,
    payment: payment == null ? this.payment : payment(),
    moveTo: moveTo == null ? this.moveTo : moveTo(),
    pot: pot == null ? this.pot : pot(),
    items: items ?? this.items,
  );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'name': name,
    'amount': amount,
    'date': date,
    'category': category,
    'categoryCorrected': categoryCorrected,
    'payment': payment,
    'moveTo': moveTo,
    'pot': pot,
    'items': [for (final i in items) i.toJson()],
  };
}

enum ReviewReason {
  unsure,
  noTransaction,
  unreadable,
  amountMismatch,
  amountSmall,
  dateOdd,
  newCategory,
  unknownPot,
  potShort,
  photo,
  sumMismatch,
  moveUnclear,
}

class Category {
  const Category({required this.id, required this.name, required this.kind, this.fallback = false});

  final int id;
  final String name;

  /// Cuma [TxType.expense] atau [TxType.income].
  final TxType kind;

  /// "Lainnya": tidak bisa dihapus atau diganti nama.
  final bool fallback;
}

class Pot {
  const Pot({required this.id, required this.name, this.target, required this.balance});

  final int id;
  final String name;
  final int? target;
  final int balance;
}

/// Tempat uang: dompet digital, bank, atau tunai.
class Source {
  const Source({required this.id, required this.name, required this.balance});

  final int id;
  final String name;
  final int balance;
}
