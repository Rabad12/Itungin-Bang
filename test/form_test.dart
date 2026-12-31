import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/form.dart';
import 'package:itungin_bang/logic/models.dart';

import 'helpers.dart';

const categories = [
  Category(id: 1, name: 'Belanja', kind: TxType.expense),
  Category(id: 2, name: 'Gaji', kind: TxType.income),
];
const pots = [Pot(id: 1, name: 'Liburan', balance: 0)];

void main() {
  String? error(Tx t) => txError(t, categories, pots);

  test('catatan benar', () {
    expect(error(expense(80000)), isNull);
    expect(error(income(80000)), isNull);
    expect(error(potTx(TxType.save, 80000)), isNull);
    expect(error(move(80000)), isNull);
  });

  test('catatan salah punya pesan', () {
    final bad = {
      'nominal 0': expense(0),
      'nama kosong': expense(1000, name: ' '),
      'tanggal ngaco': expense(1000, date: '2026-02-31'),
      'kategori tidak ada': expense(1000, category: 'Skincare'),
      'kategori salah jenis': expense(1000, category: 'Gaji'),
      'kategori kosong': expense(1000).copyWith(category: () => null),
      'pos kosong': potTx(TxType.save, 1000).copyWith(pot: () => null),
      'pos tidak ada': potTx(TxType.save, 1000, pot: 'Rumah'),
      'pindah tanpa asal': move(1000, from: null),
      'pindah tanpa tujuan': move(1000, to: null),
      'pindah ke tempat yang sama': move(1000, from: 'gopay'),
      'barang tanpa nama': expense(
        1000,
        items: const [Item(name: '', price: 1000, category: 'Belanja')],
      ),
      'kategori barang tidak ada': expense(
        1000,
        items: const [Item(name: 'x', price: 1000, category: 'Y')],
      ),
    };
    bad.forEach((name, t) => expect(error(t), isNotNull, reason: name));
  });

  test('emptyTx memakai tanggal ketik', () {
    final t = emptyTx('2026-12-31T23:59:00');
    expect((t.type, t.date, t.amount), (TxType.expense, '2026-12-31', 0));
  });

  test('ganti kategori ditandai sebagai koreksi', () {
    final before = [expense(1000)];
    expect(markCorrections(before, [expense(1000, category: 'Jajan')]).single.categoryCorrected, isTrue);
    expect(markCorrections(before, [expense(2000)]).single.categoryCorrected, isFalse);
    final corrected = [expense(1000, corrected: true)];
    expect(markCorrections(corrected, [expense(2000)]).single.categoryCorrected, isTrue);
    expect(markCorrections([], [expense(1000)]).single.categoryCorrected, isFalse);
  });

  test('selisih struk', () {
    expect(
      difference(
        expense(
          80000,
          items: const [Item(name: 'a', price: 75000, category: 'Belanja')],
        ),
      ),
      5000,
    );
    expect(difference(expense(80000)), 0);
  });

  test('semua alasan punya teks', () {
    expect(reasonText.keys.toSet(), ReviewReason.values.toSet());
  });
}
