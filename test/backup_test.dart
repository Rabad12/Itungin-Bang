import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/backup.dart';
import 'package:itungin_bang/logic/db.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

const now = '2026-12-30T12:00:00';

Future<void> fill(Store store) async {
  await store.addCategory('Skincare', TxType.expense);
  await store.savePot(name: 'Liburan', target: 3000000);
  await addSaved(store, [
    expense(
      80000,
      corrected: true,
      items: const [Item(name: 'Sabun', price: 75000, category: 'Skincare')],
    ),
    income(5000000),
    potTx(TxType.save, 500000),
    move(100000),
  ]);
  await store.saveSource(name: 'OVO', balance: 25000);
  final r = await store.addEntry(rawText: 'makan cepek', createdAt: now);
  await store.setReview(r, Decision(txs: [expense(100000)], reasons: const [ReviewReason.amountMismatch]));
  await store.addEntry(rawText: 'kopi 25k', createdAt: now);
}

void main() {
  late Database db;
  late Store store;

  setUp(() async {
    db = await openTestDb();
    store = Store(db);
    await fill(store);
  });
  tearDown(() => db.close());

  Map<String, Object?> decode(String s) => jsonDecode(s) as Map<String, Object?>;

  test('ekspor lalu impor menghasilkan data yang sama', () async {
    final first = await exportData(db, now);
    final other = await openTestDb();
    final backup = checkBackup(first);
    expect(backup.entryCount, 3);
    await importData(other, backup);
    final second = await exportData(other, '2027-01-01T00:00:00');
    expect(decode(second)..remove('exportedAt'), decode(first)..remove('exportedAt'));
    expect((await Store(other).monthSummary('2026-12')), await store.monthSummary('2026-12'));
    final sources = [for (final s in await store.listSources()) (s.name, s.balance)];
    expect(sources, contains(('OVO', 25000)));
    expect([for (final s in await Store(other).listSources()) (s.name, s.balance)], sources);
    await other.close();
  });

  test('entry foto yang belum selesai tidak ikut', () async {
    await store.addEntry(rawText: 'struk-rahasia', photo: 'a.jpg', createdAt: now);
    final text = await exportData(db, now);
    expect(text, isNot(contains('struk-rahasia')));
    expect(text, isNot(contains('a.jpg')));
  });

  test('file rusak ditolak', () async {
    final good = await exportData(db, now);
    String change(void Function(Map<String, Object?>) f) {
      final m = decode(good);
      f(m);
      return jsonEncode(m);
    }

    Map<String, Object?> first(Map<String, Object?> m, String table) =>
        (m[table] as List).first as Map<String, Object?>;

    final bad = {
      'bukan json': 'halo',
      'bukan objek': '[]',
      'aplikasi lain': change((m) => m['app'] = 'lain'),
      'versi 2': change((m) => m['version'] = 2),
      'tabel hilang': change((m) => m.remove('items')),
      'nominal pecahan': change((m) => first(m, 'transactions')['amount'] = 80.5),
      'nominal minus': change((m) => first(m, 'transactions')['amount'] = -5),
      'jenis asing': change((m) => first(m, 'transactions')['type'] = 'beli'),
      'tanggal asing': change((m) => first(m, 'transactions')['date'] = 'kemarin'),
      'kategori hilang': change((m) => first(m, 'transactions')['category_id'] = 999),
      'entry hilang': change((m) => first(m, 'transactions')['entry_id'] = 999),
      'barang tanpa induk': change((m) => first(m, 'items')['transaction_id'] = 999),
      'status asing': change((m) => first(m, 'entries')['status'] = 'x'),
      'draft rusak': change((m) => first(m, 'entries')['drafts_json'] = '[{}]'),
      'tanpa Lainnya': change((m) {
        for (final c in m['categories'] as List) {
          (c as Map)['fallback'] = 0;
        }
      }),
      'kolom asing': change((m) => first(m, 'pots')['x); DROP TABLE pots;--'] = 1),
    };
    bad.forEach((name, text) => expect(() => checkBackup(text), throwsA(isA<DataError>()), reason: name));
  });

  test('gagal di tengah impor membuat data lama utuh', () async {
    final before = decode(await exportData(db, now));
    final m = decode(await exportData(db, now));
    // Id kembar lolos pemeriksaan bentuk, tapi ditolak database.
    (m['pots'] as List).add((m['pots'] as List).first);
    await expectLater(importData(db, Backup(m, 3)), throwsA(anything));
    expect(decode(await exportData(db, now)), before);
  });
}
