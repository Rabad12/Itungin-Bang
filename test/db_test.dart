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
}
