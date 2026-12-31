import 'amount.dart';
import 'models.dart';

class ParseContext {
  const ParseContext({
    required this.createdDate,
    required this.categories,
    required this.pots,
    required this.payments,
    required this.remembered,
  });

  /// Tanggal lokal saat user mengetik, acuan untuk "kemarin".
  final String createdDate;
  final List<Category> categories;
  final List<Pot> pots;

  /// Nama sumber uang yang ada.
  final List<String> payments;

  /// Nama huruf kecil ke kategori hasil koreksi user.
  final Map<String, String> remembered;
}

class Decision {
  const Decision({required this.txs, this.reasons = const [], this.newCategories = const []});

  final List<Tx> txs;

  /// Kosong berarti boleh langsung disimpan.
  final List<ReviewReason> reasons;
  final List<String> newCategories;
}

/// Sebutan lain untuk uang tunai, semuanya disimpan sebagai [cashName].
const cashWords = ['cash', 'dompet', 'kontan', 'duit cash', 'uang cash', 'uang tunai', 'tunai'];
const cashName = 'Tunai';

const moveName = 'Pindah uang';

/// Cara bayar yang rapi. [known] membuat "gopay" ikut ejaan "GoPay" yang sudah dipakai.
String? cleanPayment(String? payment, [Iterable<String> known = const []]) {
  final p = _text(payment);
  if (p == null) return null;
  return cashWords.contains(p.toLowerCase()) ? cashName : _match(known, p) ?? p;
}

bool isRealDate(String s) {
  final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? DateTime.tryParse(s) : null;
  // DateTime menggeser 31 Februari ke Maret, jadi bandingkan balik.
  return d != null && d.toIso8601String().startsWith(s);
}

/// Hasil AI yang bentuknya benar, atau null.
List<ParsedTx>? validateParsed(Object? json) {
  if (json case {'transactions': final List<Object?> list}) {
    final txs = [for (final t in list) _parsedTx(t)];
    return txs.contains(null) ? null : txs.cast<ParsedTx>();
  }
  return null;
}

ParsedTx? _parsedTx(Object? json) {
  if (json is! Map<String, Object?>) return null;
  final type = TxType.values.asNameMap()[json['type']];
  final items = json['items'];
  if (type == null || items is! List) return null;
  if (json case {'name': final String name, 'amount': final int amount, 'date': final String date} when amount >= 0) {
    final parsedItems = <Item>[];
    for (final i in items) {
      if (i case {'name': final String name, 'price': final int price, 'category': final String category}) {
        parsedItems.add(Item(name: name.trim(), price: price, category: category));
      } else {
        return null;
      }
    }
    return ParsedTx(
      type: type,
      name: name.trim(),
      amount: amount,
      date: date,
      category: _text(json['category']),
      typedCategory: _text(json['typedCategory']),
      payment: _text(json['payment']),
      moveTo: _text(json['moveTo']),
      pot: _text(json['pot']),
      unsure: json['unsure'] != false,
      items: parsedItems,
    );
  }
  return null;
}

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// Memutuskan hasil AI boleh langsung disimpan atau harus dicek user dulu.
Decision decide(String rawText, bool isPhoto, List<ParsedTx> parsed, ParseContext ctx) {
  if (parsed.isEmpty) return const Decision(txs: [], reasons: [ReviewReason.noTransaction]);

  final reasons = <ReviewReason>{if (isPhoto) ReviewReason.photo};
  final newCategories = <String>{};
  final balances = {for (final p in ctx.pots) p.name: p.balance};

  // Kalau jumlahnya pas, tiap catatan dicocokkan ke potongannya sendiri,
  // supaya nominal yang tertukar ketahuan.
  final parts = [
    for (final s in rawText.split(RegExp(r'\n|(?<!\d),|,(?!\d)')))
      if (s.trim().isNotEmpty) s.trim(),
  ];
  final perPart = parts.length == parsed.length;
  final unused = extractAmounts(rawText).where((n) => n >= 1000).toList();

  final txs = <Tx>[];
  for (final (i, p) in parsed.indexed) {
    final source = perPart ? parts[i] : rawText;

    if (p.unsure) reasons.add(ReviewReason.unsure);
    if (p.amount < 1000) reasons.add(ReviewReason.amountSmall);
    if (!isRealDate(p.date) || p.date.compareTo(ctx.createdDate) > 0) reasons.add(ReviewReason.dateOdd);
    if (!isPhoto && !extractAmounts(source).contains(p.amount)) reasons.add(ReviewReason.amountMismatch);
    unused.remove(p.amount);

    if (p.type.usesPot) {
      final pot = _match(ctx.pots.map((x) => x.name), p.pot);
      if (pot == null) {
        reasons.add(ReviewReason.unknownPot);
      } else {
        balances[pot] = balances[pot]! + (p.type == TxType.save ? p.amount : -p.amount);
        if (balances[pot]! < 0) reasons.add(ReviewReason.potShort);
      }
      txs.add(
        Tx(
          type: p.type,
          name: pot ?? p.pot ?? p.name,
          amount: p.amount,
          date: p.date,
          payment: cleanPayment(p.payment, ctx.payments),
          pot: pot ?? p.pot,
        ),
      );
      continue;
    }

    if (p.type == TxType.move) {
      final from = cleanPayment(p.payment, ctx.payments), to = cleanPayment(p.moveTo, ctx.payments);
      // Tujuan yang belum ada bisa jadi nama orang, dan transfer ke orang itu pengeluaran.
      if (from == null || from == to || !ctx.payments.contains(to)) reasons.add(ReviewReason.moveUnclear);
      txs.add(Tx(type: p.type, name: moveName, amount: p.amount, date: p.date, payment: from, moveTo: to));
      continue;
    }

    final kind = ctx.categories.where((c) => c.kind == p.type);
    final names = kind.map((c) => c.name);
    final fallback = kind.firstWhere((c) => c.fallback).name;
    var typed = _leadingCategory(source, names) ?? _matchTyped(names, p.typedCategory);
    if (typed == null && _isNewCategory(p, rawText)) {
      typed = p.typedCategory![0].toUpperCase() + p.typedCategory!.substring(1);
      newCategories.add(typed);
      reasons.add(ReviewReason.newCategory);
    }
    final items = p.type == TxType.expense ? p.items : const <Item>[];
    if (items.isNotEmpty && items.fold(0, (sum, x) => sum + x.price) != p.amount) {
      reasons.add(ReviewReason.sumMismatch);
    }
    txs.add(
      Tx(
        type: p.type,
        name: p.name,
        amount: p.amount,
        date: p.date,
        category: typed ?? _match(names, ctx.remembered[p.name.toLowerCase()]) ?? _match(names, p.category) ?? fallback,
        payment: cleanPayment(p.payment, ctx.payments),
        items: [for (final x in items) x.copyWith(category: typed ?? _match(names, x.category) ?? fallback)],
      ),
    );
  }

  if (!isPhoto && unused.isNotEmpty) reasons.add(ReviewReason.amountMismatch);
  return Decision(
    txs: txs,
    reasons: reasons.toList()..sort((a, b) => a.index - b.index),
    newCategories: newCategories.toList(),
  );
}

String? _match(Iterable<String> names, String? wanted) {
  final w = wanted?.trim().toLowerCase();
  return names.where((n) => n.toLowerCase() == w).firstOrNull;
}

/// Kategori yang ditulis user: nama lengkapnya, atau satu katanya ("makan" untuk "Makan & minum").
String? _matchTyped(Iterable<String> names, String? typed) {
  final t = typed?.trim().toLowerCase();
  return _match(names, t) ?? names.where((n) => n.toLowerCase().split(' ').contains(t)).firstOrNull;
}

String? _leadingCategory(String text, Iterable<String> names) {
  final lower = text.toLowerCase();
  final whole = names.where(
    (n) => RegExp('^${RegExp.escape(n.toLowerCase())}(?![\\p{L}\\d])', unicode: true).hasMatch(lower),
  );
  return whole.firstOrNull ?? _matchTyped(names, RegExp(r'^\p{L}+(?![\p{L}\d])', unicode: true).stringMatch(lower));
}

/// AI kadang mengisi typedCategory dengan tebakannya atau nama tokonya.
bool _isNewCategory(ParsedTx p, String rawText) {
  final typed = p.typedCategory?.toLowerCase();
  return typed != null && typed != p.name.toLowerCase() && rawText.toLowerCase().contains(typed);
}
