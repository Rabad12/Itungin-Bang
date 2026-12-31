import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';

const expenseNames = ['Makan & minum', 'Jajan', 'Belanja', 'Transport', 'Tagihan', 'Hiburan', 'Kesehatan', 'Lainnya'];

final categories = [
  for (final (i, n) in expenseNames.indexed)
    Category(id: i + 1, name: n, kind: TxType.expense, fallback: n == 'Lainnya'),
  const Category(id: 9, name: 'Gaji', kind: TxType.income),
  const Category(id: 10, name: 'Lainnya', kind: TxType.income, fallback: true),
];

ParseContext ctx({Map<String, String> remembered = const {}}) => ParseContext(
  createdDate: '2026-12-30',
  categories: categories,
  pots: const [Pot(id: 1, name: 'Liburan', balance: 500000)],
  payments: const ['GoPay'],
  remembered: remembered,
);

ParsedTx tx({
  TxType type = TxType.expense,
  String name = 'Indomaret',
  int amount = 80000,
  String date = '2026-12-30',
  String? category = 'Belanja',
  String? typed,
  String? pot,
  String? payment = 'GoPay',
  String? moveTo,
  bool unsure = false,
  List<Item> items = const [],
}) => ParsedTx(
  type: type,
  name: name,
  amount: amount,
  date: date,
  category: category,
  typedCategory: typed,
  payment: payment,
  moveTo: moveTo,
  pot: pot,
  unsure: unsure,
  items: items,
);

Decision text(String raw, List<ParsedTx> parsed, {Map<String, String> remembered = const {}}) =>
    decide(raw, false, parsed, ctx(remembered: remembered));

void main() {
  test('ketikan jelas langsung simpan', () {
    final d = text('indomaret 80K gopay', [tx()]);
    expect(d.reasons, isEmpty);
    expect(d.txs.single.category, 'Belanja');
    expect(d.txs.single.payment, 'GoPay');
    expect(d.txs.single.amount, 80000);
  });

  test('AI ragu harus dicek', () {
    expect(text('indomaret 80k', [tx(unsure: true)]).reasons, [ReviewReason.unsure]);
  });

  group('kategori', () {
    test('yang diketik di depan mengalahkan tebakan AI', () {
      final d = text('jajan indomaret 80K gopay', [tx()]);
      expect(d.txs.single.category, 'Jajan');
      expect(d.reasons, isEmpty);
    });

    test('yang diketik mengalahkan koreksi yang diingat', () {
      final d = text('belanja indomaret 80k', [tx(category: 'Jajan')], remembered: {'indomaret': 'Jajan'});
      expect(d.txs.single.category, 'Belanja');
    });

    test('koreksi yang diingat mengalahkan tebakan AI', () {
      final d = text('indomaret 80k', [tx()], remembered: {'indomaret': 'Jajan'});
      expect(d.txs.single.category, 'Jajan');
    });

    test('yang diketik di tengah dikenali lewat AI', () {
      expect(text('kemaren jajan indomaret 80k', [tx(typed: 'jajan')]).txs.single.category, 'Jajan');
    });

    test('awalan yang bukan kata utuh tidak dihitung', () {
      final d = text('jajanan pasar 20k', [tx(name: 'Jajanan pasar', amount: 20000, category: 'Makan & minum')]);
      expect(d.txs.single.category, 'Makan & minum');
    });

    test('yang belum ada ditanyakan dulu', () {
      final d = text('skincare guardian 100k', [tx(name: 'Guardian', amount: 100000, typed: 'skincare')]);
      expect(d.reasons, [ReviewReason.newCategory]);
      expect(d.newCategories, ['Skincare']);
    });

    test('cara bayar: dompet dan cash jadi Tunai, lainnya ikut ejaan lama', () {
      for (final p in ['dompet', 'Cash', 'tunai', 'uang cash']) {
        expect(cleanPayment(p), 'Tunai');
      }
      expect(cleanPayment('dompet digital'), 'dompet digital');
      expect(cleanPayment(' gopay ', ['BCA', 'GoPay']), 'GoPay');
      expect(cleanPayment(' '), isNull);
      expect(cleanPayment(null), isNull);
    });

    test('satu kata dari nama kategori sudah cukup', () {
      final warteg = tx(name: 'Warteg', amount: 20000, typed: 'makan');
      expect(text('makan warteg 20k', [warteg]).txs.single.category, 'Makan & minum');
      final late = text('kemaren makan warteg 20k', [warteg]);
      expect(late.txs.single.category, 'Makan & minum');
      expect(late.reasons, isEmpty);
    });

    test('ngaco dari AI jadi Lainnya', () {
      expect(text('indomaret 80k', [tx(category: 'Ngaco')]).txs.single.category, 'Lainnya');
    });

    test('dicocokkan per potongan ketikan', () {
      final d = text('jajan indomaret 80k, belanja rita 120k bca', [
        tx(category: 'Belanja'),
        tx(name: 'Rita', amount: 120000, category: 'Jajan'),
      ]);
      expect([for (final t in d.txs) t.category], ['Jajan', 'Belanja']);
      expect(d.reasons, isEmpty);
    });

    test('pemasukan memakai kategori pemasukan', () {
      final d = text('gaji 5jt bca', [tx(type: TxType.income, name: 'Gaji', amount: 5000000, category: 'Belanja')]);
      expect(d.txs.single.category, 'Gaji');
    });
  });

  group('nominal', () {
    void mismatch(String raw, List<ParsedTx> parsed) =>
        expect(text(raw, parsed).reasons, contains(ReviewReason.amountMismatch));

    test('cepek tidak punya angka', () => mismatch('makan cepek', [tx(amount: 100000)]));
    test('dikali jumlah oleh AI', () => mismatch('2 kopi 25k', [tx(amount: 50000)]));
    test('tertukar antar catatan', () {
      mismatch('kopi 25k ovo, parkir 5k cash', [tx(name: 'Kopi', amount: 5000), tx(name: 'Parkir', amount: 25000)]);
    });
    test('ada yang terlewat', () {
      mismatch('kopi 25k ovo, parkir 5k cash', [tx(name: 'Kopi', amount: 25000)]);
    });
    test('di bawah seribu', () {
      expect(text('indomaret 80', [tx(amount: 80)]).reasons, [ReviewReason.amountSmall]);
    });
    test('desimal koma tidak dianggap pemisah catatan', () {
      expect(text('laptop 1,5jt', [tx(amount: 1500000)]).reasons, isEmpty);
    });
  });

  test('bukan transaksi harus dicek', () {
    expect(text('halo', []).reasons, [ReviewReason.noTransaction]);
  });

  group('tabungan', () {
    ParsedTx save(int amount, String pot) => tx(type: TxType.save, name: 'x', amount: amount, pot: pot);
    ParsedTx take(int amount) => tx(type: TxType.withdraw, name: 'x', amount: amount, pot: 'liburan');

    test('nabung ke pos yang ada langsung simpan', () {
      final d = text('nabung 500k liburan', [save(500000, 'liburan')]);
      expect(d.reasons, isEmpty);
      expect(d.txs.single.pot, 'Liburan');
      expect(d.txs.single.name, 'Liburan');
      expect(d.txs.single.category, isNull);
    });
    test('pos tidak ada', () {
      final d = text('nabung 500k rumah', [save(500000, 'rumah')]);
      expect(d.reasons, [ReviewReason.unknownPot]);
      expect(d.txs.single.pot, 'rumah');
    });
    test('ambil melebihi isi', () {
      expect(text('ambil 600k liburan', [take(600000)]).reasons, [ReviewReason.potShort]);
    });
    test('dua kali ambil melebihi isi', () {
      final d = text('ambil 300k liburan, ambil 300k liburan', [take(300000), take(300000)]);
      expect(d.reasons, [ReviewReason.potShort]);
    });
  });

  group('pindah uang', () {
    Decision d(String? from, String? to) =>
        text('tf 100rb', [tx(type: TxType.move, name: 'x', amount: 100000, payment: from, moveTo: to)]);

    test('dua ujung jelas langsung simpan, asal baru boleh', () {
      final t = d('jago', 'gopay');
      expect(t.reasons, isEmpty);
      expect((t.txs.single.title, t.txs.single.category), ('jago → GoPay', null));
    });
    test('ujung yang kosong, sama, atau tujuan yang belum ada harus dicek', () {
      for (final (from, to) in [(null, 'gopay'), ('jago', null), ('GOPAY', 'gopay'), ('gopay', 'Mama')]) {
        expect(d(from, to).reasons, [ReviewReason.moveUnclear], reason: '$from ke $to');
      }
      expect(d('gopay', 'Mama').txs.single.moveTo, 'Mama');
    });
    test('biaya admin jadi pengeluaran sendiri', () {
      final r = text('tf ke gopay dari jago 100rb admin 1rb', [
        tx(type: TxType.move, name: 'x', amount: 100000, payment: 'jago', moveTo: 'gopay'),
        tx(name: 'Admin', amount: 1000, payment: 'jago'),
      ]);
      expect(r.reasons, isEmpty);
      expect([for (final t in r.txs) t.type], [TxType.move, TxType.expense]);
    });
  });

  test('tanggal masa depan atau tidak ada harus dicek', () {
    expect(text('indomaret 80k', [tx(date: '2026-12-31')]).reasons, [ReviewReason.dateOdd]);
    expect(text('indomaret 80k', [tx(date: '2026-02-31')]).reasons, [ReviewReason.dateOdd]);
    expect(text('indomaret 80k', [tx(date: '2026-12-29')]).reasons, isEmpty);
  });

  group('foto', () {
    List<Item> items(int soap) => [
      Item(name: 'Sabun', price: soap, category: 'Belanja'),
      const Item(name: 'Kopi x2', price: 20000, category: 'Makan & minum'),
      const Item(name: 'Rokok', price: 30000, category: 'Ngaco'),
    ];

    test('selalu dicek', () {
      final d = decide('', true, [tx(items: items(30000))], ctx());
      expect(d.reasons, [ReviewReason.photo]);
      expect(d.txs.single.items.last.category, 'Lainnya');
    });
    test('jumlah barang beda dari total ditandai', () {
      final d = decide('', true, [tx(items: items(25000))], ctx());
      expect(d.reasons, [ReviewReason.photo, ReviewReason.sumMismatch]);
    });
    test('kategori yang diketik berlaku untuk semua barang', () {
      final t = decide('jajan', true, [tx(items: items(30000))], ctx()).txs.single;
      expect(t.category, 'Jajan');
      expect({for (final i in t.items) i.category}, {'Jajan'});
    });
  });

  group('validateParsed', () {
    Map<String, Object?> json([Map<String, Object?> over = const {}]) => {
      'transactions': [
        {
          'type': 'expense',
          'name': 'Indomaret',
          'amount': 80000,
          'date': '2026-12-30',
          'category': 'Belanja',
          'typedCategory': null,
          'payment': 'GoPay',
          'pot': null,
          'unsure': false,
          'items': [
            {'name': 'Sabun', 'price': 80000, 'category': 'Belanja'},
          ],
          ...over,
        },
      ],
    };

    test('bentuk benar', () {
      final t = validateParsed(json())!.single;
      expect(t.amount, 80000);
      expect(t.items.single.name, 'Sabun');
    });
    test('tujuan pindah uang dibaca', () {
      expect(validateParsed(json({'type': 'move', 'moveTo': ' GoPay '}))!.single.moveTo, 'GoPay');
    });
    test('teks kosong dianggap tidak ada', () {
      expect(validateParsed(json({'payment': ' ', 'typedCategory': ''}))!.single.payment, isNull);
    });
    for (final bad in <Map<String, Object?>>[
      {'amount': 80.5},
      {'amount': -1},
      {'amount': '80000'},
      {'type': 'beli'},
      {'name': null},
      {'items': 'x'},
    ]) {
      test('ditolak: $bad', () => expect(validateParsed(json(bad)), isNull));
    }
    test('bukan objek ditolak', () => expect(validateParsed('halo'), isNull));
  });
}
