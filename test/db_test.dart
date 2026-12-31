import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/db.dart';
import 'package:itungin_bang/logic/gemini.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

const reviewDecision = Decision(
  txs: [Tx(type: TxType.expense, name: 'Makan', amount: 100000, date: '2026-12-30', category: 'Lainnya')],
  reasons: [ReviewReason.amountMismatch],
  newCategories: ['Skincare'],
);

void main() {
  late Database db;
  late Store store;

  setUp(() async {
    db = await openTestDb();
    store = Store(db);
  });
  tearDown(() => db.close());

  Future<int> categoryId(String name, [TxType kind = TxType.expense]) async =>
      (await store.listCategories()).firstWhere((c) => c.name == name && c.kind == kind).id;

  test('kategori bawaan ada sekali walau dibuka dua kali', () async {
    final dir = await Directory.systemTemp.createTemp('itungin');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/a.db';
    await (await openAppDb(databaseFactoryFfiNoIsolate, path)).close();
    final again = await openAppDb(databaseFactoryFfiNoIsolate, path);
    final all = await Store(again).listCategories();
    await again.close();
    List<String> names(TxType k) => [
      for (final c in all)
        if (c.kind == k) c.name,
    ];
    expect(names(TxType.expense), [
      'Makan & minum', 'Jajan', 'Belanja', 'Transport', 'Tagihan', 'Hiburan', 'Kesehatan', 'Lainnya', //
    ]);
    expect(names(TxType.income), ['Gaji', 'Lainnya']);
  });

  group('saveEntry', () {
    test('menyimpan dan mengganti, bukan menambah', () async {
      final id = await addSaved(store, [
        expense(
          80000,
          items: const [Item(name: 'Sabun', price: 80000, category: 'Belanja')],
        ),
      ]);
      await store.saveEntry(id, [expense(90000)]);
      final e = (await store.getEntry(id))!;
      expect(e.status, EntryStatus.done);
      expect(e.txs.single.amount, 90000);
      expect(e.txs.single.items, isEmpty);
      expect((await store.monthSummary('2026-12')).expense, 90000);
      expect(await db.query('items'), isEmpty);
    });

    test('kategori tidak dikenal gagal dan data lama utuh', () async {
      final id = await addSaved(store, [expense(80000)]);
      await expectLater(store.saveEntry(id, [expense(1000, category: 'Ngaco')]), throwsA(isA<DataError>()));
      expect((await store.getEntry(id))!.txs.single.amount, 80000);
    });

    test('onlyIfPending tidak menimpa yang sudah selesai atau dihapus', () async {
      final id = await addSaved(store, [expense(80000)]);
      expect(await store.saveEntry(id, [expense(1000)], onlyIfPending: true), isFalse);
      expect((await store.getEntry(id))!.txs.single.amount, 80000);
      await store.deleteEntry(id);
      expect(await store.saveEntry(id, [expense(1000)], onlyIfPending: true), isFalse);
      expect(await store.setReview(id, reviewDecision), isFalse);
      expect((await store.monthSummary('2026-12')).expense, 0);
    });
  });

  test('pending dan review tidak ikut dihitung', () async {
    await store.addEntry(rawText: 'kopi 25k', createdAt: '2026-12-30T10:00:00');
    final r = await store.addEntry(rawText: 'makan cepek', createdAt: '2026-12-30T10:00:00');
    expect(await store.setReview(r, reviewDecision), isTrue);
    expect((await store.monthSummary('2026-12')).expense, 0);
    expect(await store.categoryTotals('2026-12'), isEmpty);
    final e = (await store.getEntry(r))!;
    expect(e.status, EntryStatus.review);
    expect(e.drafts.single.amount, 100000);
    expect(e.reasons, [ReviewReason.amountMismatch]);
    expect(e.newCategories, ['Skincare']);
  });

  test('error tersimpan dan hilang setelah disimpan', () async {
    final id = await store.addEntry(rawText: 'kopi 25k', createdAt: '2026-12-30T10:00:00');
    await store.setError(id, ReadError.quota);
    expect((await store.listPending()).single.error, ReadError.quota);
    await store.saveEntry(id, [expense(25000)]);
    expect((await store.getEntry(id))!.error, isNull);
  });

  test('struk dibagi per kategori barang dan jumlahnya tetap sama', () async {
    await addSaved(store, [
      expense(
        80000,
        items: const [
          Item(name: 'Sabun', price: 30000, category: 'Belanja'),
          Item(name: 'Kopi', price: 20000, category: 'Makan & minum'),
          Item(name: 'Rokok', price: 25000, category: 'Lainnya'),
        ],
      ),
    ]);
    final totals = {for (final t in await store.categoryTotals('2026-12')) t.name: t.total};
    expect(totals, {'Belanja': 35000, 'Makan & minum': 20000, 'Lainnya': 25000});
    final coffee = await store.categorySpending('2026-12', await categoryId('Makan & minum'));
    expect((coffee.single.name, coffee.single.amount), ('Indomaret', totals['Makan & minum']));
    expect(await store.categorySpending('2026-12', await categoryId('Jajan')), isEmpty);
  });

  test('nabung bukan pengeluaran, ambil bukan pemasukan', () async {
    await store.savePot(name: 'Liburan', target: 3000000);
    await addSaved(store, [potTx(TxType.save, 500000)]);
    await addSaved(store, [potTx(TxType.withdraw, 200000, date: '2026-12-31')]);
    expect(await store.monthSummary('2026-12'), (income: 0, expense: 0, saved: 300000));
    final pot = (await store.listPots()).single;
    expect(pot.balance, 300000);
    expect(pot.target, 3000000);
    final history = await store.potHistory(pot.id);
    expect([for (final h in history) (h.type, h.amount)], [(TxType.withdraw, 200000), (TxType.save, 500000)]);
  });

  test('tren enam bulan melewati tahun baru', () async {
    await addSaved(store, [expense(70000, date: '2026-12-01'), income(5000000, date: '2027-01-02')]);
    final trend = await store.monthlyTrend('2027-01', 6);
    expect([for (final m in trend) m.month], ['2026-08', '2026-09', '2026-10', '2026-11', '2026-12', '2027-01']);
    expect(trend.first, (month: '2026-08', income: 0, expense: 0));
    expect(trend[4].expense, 70000);
    expect(trend[5].income, 5000000);
  });

  group('kategori', () {
    test('hapus memindahkan transaksi dan barang ke Lainnya', () async {
      await addSaved(store, [
        expense(50000, category: 'Jajan'),
        expense(
          30000,
          items: const [Item(name: 'Chiki', price: 10000, category: 'Jajan')],
        ),
      ]);
      await store.deleteCategory(await categoryId('Jajan'));
      final totals = {for (final t in await store.categoryTotals('2026-12')) t.name: t.total};
      expect(totals, {'Lainnya': 60000, 'Belanja': 20000});
    });
    test('Lainnya terkunci', () async {
      final id = await categoryId('Lainnya');
      await expectLater(store.deleteCategory(id), throwsA(isA<DataError>()));
      await expectLater(store.renameCategory(id, 'Apa aja'), throwsA(isA<DataError>()));
    });
    test('nama kembar ditolak tanpa peduli huruf besar', () async {
      await expectLater(store.addCategory(' jajan ', TxType.expense), throwsA(isA<DataError>()));
      await expectLater(store.renameCategory(await categoryId('Belanja'), 'JAJAN'), throwsA(isA<DataError>()));
      await expectLater(store.addCategory('  ', TxType.expense), throwsA(isA<DataError>()));
    });
    test('tambah dan ganti nama', () async {
      final id = await store.addCategory('Skincare', TxType.expense);
      await store.renameCategory(id, 'Perawatan');
      expect(await categoryId('Perawatan'), id);
    });
  });

  group('pos', () {
    test('nama kembar ditolak', () async {
      await store.savePot(name: 'Liburan');
      await expectLater(store.savePot(name: 'liburan'), throwsA(isA<DataError>()));
    });
    test('yang masih berisi tidak bisa dihapus, yang kosong bisa', () async {
      final id = await store.savePot(name: 'Liburan');
      final entry = await addSaved(store, [potTx(TxType.save, 500000)]);
      await expectLater(store.deletePot(id), throwsA(isA<DataError>()));
      await addSaved(store, [potTx(TxType.withdraw, 500000)]);
      await store.deletePot(id);
      expect(await store.listPots(), isEmpty);
      expect((await store.getEntry(entry))!.txs.single.name, 'Liburan');
    });
    test('ganti nama ikut di catatan lama', () async {
      final id = await store.savePot(name: 'Liburan');
      final entry = await addSaved(store, [potTx(TxType.save, 500000)]);
      await store.savePot(id: id, name: 'Jepang', target: 9000000);
      final t = (await store.getEntry(entry))!.txs.single;
      expect(t.pot, 'Jepang');
      expect((await store.listPots()).single.target, 9000000);
    });
  });

  test('parseContext berisi koreksi terbaru dan cara bayar unik', () async {
    await addSaved(store, [expense(1000, category: 'Jajan', corrected: true)]);
    await addSaved(store, [expense(1000, name: 'INDOMARET', category: 'Tagihan', corrected: true, payment: 'gopay')]);
    await addSaved(store, [expense(1000, name: 'Rita', category: 'Jajan', payment: 'BCA')]);
    final c = await store.parseContext('2026-12-31T23:59:00');
    expect(c.createdDate, '2026-12-31');
    expect(c.remembered, {'indomaret': 'Tagihan'});
    expect(c.payments, hasLength(2));
    expect(c.categories, hasLength(10));
  });

  test('daftar per bulan: selesai ikut tanggal catatan, sisanya ikut waktu ketik', () async {
    final old = await addSaved(store, [expense(1000, date: '2026-11-30')], createdAt: '2026-12-01T08:00:00');
    final a = await addSaved(store, [expense(1000, date: '2026-12-29')]);
    final b = await addSaved(store, [expense(1000, date: '2026-12-30')]);
    final p = await store.addEntry(rawText: 'kopi 25k', createdAt: '2026-12-30T11:00:00');
    expect([for (final e in await store.listEntries('2026-12')) e.id], [p, b, a]);
    expect([for (final e in await store.listEntries('2026-11')) e.id], [old]);
  });

  test('entry lintas bulan muncul di dua-duanya', () async {
    final id = await addSaved(store, [expense(5000, date: '2026-11-30'), expense(7000, date: '2026-12-01')]);
    expect([for (final e in await store.listEntries('2026-11')) e.id], [id]);
    expect([for (final e in await store.listEntries('2026-12')) e.id], [id]);
  });

  test('isi sendiri langsung tersimpan, dan batal semua kalau ada yang salah', () async {
    final id = await store.addManual([expense(80000)], createdAt: '2026-12-30T10:00:00');
    expect((await store.getEntry(id))!.status, EntryStatus.done);
    expect((await store.getEntry(id))!.txs.single.amount, 80000);
    await expectLater(
      store.addManual([expense(1000, category: 'Ga ada')], createdAt: '2026-12-30T10:00:00'),
      throwsA(isA<DataError>()),
    );
    expect(await store.listEntries('2026-12'), hasLength(1));
  });

  group('sumber pembayaran', () {
    test('digabung tanpa peduli huruf besar, yang kosong tetap dihitung', () async {
      await addSaved(store, [expense(80000, payment: 'gopay')]);
      await addSaved(store, [expense(20000, payment: 'GoPay'), expense(5000, payment: null), income(1000000)]);
      final totals = await store.paymentTotals('2026-12');
      expect([for (final t in totals) (t.name, t.total)], [('GoPay', 100000), ('Ga disebut', 5000)]);
      expect([for (final r in await store.paymentSpending('2026-12', totals.first.id)) r.amount], [20000, 80000]);
      expect((await store.paymentSpending('2026-12', totals.last.id)).single.amount, 5000);
    });

    test('pemasukan dihitung terpisah dari pengeluaran', () async {
      await addSaved(store, [income(5000000), expense(20000, payment: 'BCA')]);
      final totals = await store.paymentTotals('2026-12', type: TxType.income);
      expect([for (final t in totals) (t.name, t.total)], [('BCA', 5000000)]);
      final rows = await store.paymentSpending('2026-12', totals.single.id, type: TxType.income);
      expect(rows.single.amount, 5000000);
    });

    test('dompet dan cash disimpan sebagai Tunai', () async {
      await addSaved(store, [
        expense(1000, payment: 'dompet'),
        expense(2000, payment: 'Cash'),
        expense(3000, payment: 'BCA'),
      ]);
      expect([
        for (final t in await store.paymentTotals('2026-12')) (t.name, t.total),
      ], unorderedEquals([('Tunai', 3000), ('BCA', 3000)]));
    });

    test('catetan lama ikut dirapikan saat aplikasi dibuka', () async {
      await addSaved(store, [expense(1000)]);
      await store.db.update('transactions', {'payment': 'dompet'});
      await mergeCashNames(store.db);
      expect((await store.paymentTotals('2026-12')).single.name, 'Tunai');
    });
  });

  group('sumber uang', () {
    Future<Map<String, int>> balances() async => {for (final s in await store.listSources()) s.name: s.balance};
    Future<int> sourceId(String name) async => (await store.listSources()).firstWhere((s) => s.name == name).id;

    test('isinya ikut catatan, dan yang belum ada langsung ditambahkan', () async {
      await store.saveSource(name: 'GoPay', balance: 160000);
      await addSaved(store, [expense(20000, payment: 'gopay'), expense(20000, payment: 'ovo'), income(1000000)]);
      await addSaved(store, [expense(5000, payment: null)]);
      expect(await balances(), {'GoPay': 140000, 'ovo': -20000, 'BCA': 1000000});
    });

    test('nabung mengurangi, ambil tabungan menambah', () async {
      await store.savePot(name: 'Liburan');
      await store.saveSource(name: 'Jago', balance: 1000000);
      await addSaved(store, [
        potTx(TxType.save, 500000).copyWith(payment: () => 'Jago'),
        potTx(TxType.withdraw, 100000).copyWith(payment: () => 'Jago'),
      ]);
      expect(await balances(), {'Jago': 600000});
    });

    test('pindah uang mengubah dua sumber, bukan pengeluaran atau pemasukan', () async {
      await store.saveSource(name: 'Jago', balance: 2900000);
      await store.saveSource(name: 'GoPay', balance: 160000);
      final id = await addSaved(store, [move(100000)]);
      expect(await balances(), {'Jago': 2800000, 'GoPay': 260000});
      expect(await store.monthSummary('2026-12'), (income: 0, expense: 0, saved: 0));
      expect(await store.paymentTotals('2026-12'), isEmpty);
      expect((await store.getEntry(id))!.txs.single.title, 'Jago → GoPay');
      await store.saveEntry(id, [move(50000)]);
      expect(await balances(), {'Jago': 2850000, 'GoPay': 210000});
      await store.deleteEntry(id);
      expect(await balances(), {'Jago': 2900000, 'GoPay': 160000});
    });

    test('isi yang diketik jadi patokan baru', () async {
      await addSaved(store, [expense(20000)]);
      await store.saveSource(id: await sourceId('GoPay'), name: 'GoPay', balance: 160000);
      expect(await balances(), {'GoPay': 160000});
      await addSaved(store, [expense(10000)]);
      expect(await balances(), {'GoPay': 150000});
    });

    test('ganti nama ikut di semua catatan', () async {
      final a = await addSaved(store, [expense(20000, payment: 'jago')]);
      final b = await addSaved(store, [move(5000), move(1000, from: 'GoPay', to: 'Jago')]);
      await store.saveSource(id: await sourceId('jago'), name: 'Bank Jago', balance: 7000);
      expect((await store.getEntry(a))!.txs.single.payment, 'Bank Jago');
      expect([for (final t in (await store.getEntry(b))!.txs) t.title], ['Bank Jago → GoPay', 'GoPay → Bank Jago']);
      expect(await balances(), {'Bank Jago': 7000, 'GoPay': 4000});
    });

    test('nama kembar dan kosong ditolak, dompet jadi Tunai', () async {
      await store.saveSource(name: 'dompet', balance: 50000);
      expect(await balances(), {'Tunai': 50000});
      final id = await store.saveSource(name: 'GoPay', balance: 0);
      for (final name in ['tunai', 'cash', '  ']) {
        await expectLater(store.saveSource(name: name, balance: 0), throwsA(isA<DataError>()));
        await expectLater(store.saveSource(id: id, name: name, balance: 9), throwsA(isA<DataError>()));
      }
      expect(await balances(), {'Tunai': 50000, 'GoPay': 0});
    });

    test('hapus tidak menghapus catatan, dan bisa ditambah lagi dengan isi yang pas', () async {
      final id = await addSaved(store, [expense(20000)]);
      await store.deleteSource(await sourceId('GoPay'));
      expect(await balances(), isEmpty);
      expect((await store.getEntry(id))!.txs.single.payment, 'GoPay');
      expect((await store.paymentTotals('2026-12')).single.total, 20000);
      await store.saveSource(name: 'gopay', balance: 75000);
      expect(await balances(), {'gopay': 75000});
    });

    test('yang masih dicek belum dihitung', () async {
      final r = await store.addEntry(rawText: 'x', createdAt: '2026-12-30T10:00:00');
      await store.setReview(r, Decision(txs: [move(100000)], reasons: const [ReviewReason.unsure]));
      expect(await balances(), isEmpty);
      expect((await store.getEntry(r))!.drafts.single.moveTo, 'GoPay');
    });
  });

  test('database versi 1 naik versi tanpa kehilangan data', () async {
    final dir = await Directory.systemTemp.createTemp('itungin');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/a.db';
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          for (final sql in _version1) {
            await db.execute(sql);
          }
        },
      ),
    );
    await old.close();

    final db = await openAppDb(databaseFactoryFfiNoIsolate, path);
    addTearDown(db.close);
    final s = Store(db);
    expect(await s.monthSummary('2026-12'), (income: 3000000, expense: 360000, saved: 0));
    expect((await s.getEntry(1))!.txs, hasLength(5));
    expect((await s.getEntry(1))!.txs.first.items.single.name, 'Sabun');
    expect((await s.getEntry(2))!.drafts.single.amount, 5000);
    expect(
      {for (final x in await s.listSources()) x.name.toLowerCase(): x.balance},
      {'gopay': -240000, 'tunai': -120000, 'jago': 3000000},
    );
    await addSaved(s, [move(100000, from: 'jago')]);
    expect((await s.listSources()).firstWhere((x) => x.name == 'jago').balance, 2900000);
  });
}

/// Skema versi 1 apa adanya. Jangan diubah: ini yang sudah terpasang di HP orang.
const _version1 = [
  'CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, kind TEXT NOT NULL, fallback INTEGER NOT NULL DEFAULT 0, UNIQUE (kind, name))',
  'CREATE TABLE pots (id INTEGER PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE UNIQUE, target INTEGER)',
  "CREATE TABLE entries (id INTEGER PRIMARY KEY AUTOINCREMENT, raw_text TEXT NOT NULL, photo TEXT, created_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', drafts_json TEXT NOT NULL DEFAULT '[]', reasons_json TEXT NOT NULL DEFAULT '[]', new_categories_json TEXT NOT NULL DEFAULT '[]', error TEXT)",
  'CREATE TABLE transactions (id INTEGER PRIMARY KEY, entry_id INTEGER NOT NULL REFERENCES entries (id), type TEXT NOT NULL, name TEXT NOT NULL, amount INTEGER NOT NULL, date TEXT NOT NULL, category_id INTEGER REFERENCES categories (id), category_corrected INTEGER NOT NULL DEFAULT 0, payment TEXT, pot_id INTEGER REFERENCES pots (id))',
  'CREATE INDEX transactions_date ON transactions (date)',
  'CREATE INDEX transactions_entry ON transactions (entry_id)',
  'CREATE TABLE items (id INTEGER PRIMARY KEY, transaction_id INTEGER NOT NULL REFERENCES transactions (id), name TEXT NOT NULL, price INTEGER NOT NULL, category_id INTEGER NOT NULL REFERENCES categories (id))',
  'CREATE INDEX items_transaction ON items (transaction_id)',
  "INSERT INTO categories VALUES (1, 'Belanja', 'expense', 0), (2, 'Lainnya', 'expense', 1), (3, 'Gaji', 'income', 0), (4, 'Lainnya', 'income', 1)",
  "INSERT INTO entries (raw_text, created_at, status) VALUES ('x', '2026-12-30T10:00:00', 'done')",
  '''INSERT INTO entries (raw_text, created_at, status, drafts_json) VALUES ('kopi', '2026-12-30T10:00:00', 'review',
    '[{"type":"expense","name":"Kopi","amount":5000,"date":"2026-12-30","category":"Belanja","categoryCorrected":false,"payment":null,"pot":null,"items":[]}]')''',
  '''INSERT INTO transactions (entry_id, type, name, amount, date, category_id, payment) VALUES
    (1, 'expense', 'Indomaret', 160000, '2026-12-30', 1, 'gopay'), (1, 'expense', 'Indomaret', 80000, '2026-12-30', 1, 'GoPay'),
    (1, 'expense', 'Kopi', 20000, '2026-12-30', 1, 'dompet'), (1, 'expense', 'Makan', 100000, '2026-12-30', 1, 'Cash'),
    (1, 'income', 'Gaji', 3000000, '2026-12-30', 3, 'jago')''',
  "INSERT INTO items (transaction_id, name, price, category_id) VALUES (1, 'Sabun', 160000, 1)",
];
