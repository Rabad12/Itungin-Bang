import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/db.dart';
import 'package:itungin_bang/logic/gemini.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';
import 'package:itungin_bang/logic/queue.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late Database db;
  late Store store;
  late List<String> asked;
  late List<(int, EntryStatus)> results;

  setUp(() async {
    db = await openTestDb();
    store = Store(db);
    asked = [];
    results = [];
  });
  tearDown(() => db.close());

  ReadResult good(ParseContext ctx) => ReadResult.ok([
    ParsedTx(type: TxType.expense, name: 'Indomaret', amount: 80000, date: ctx.createdDate, category: 'Belanja'),
  ]);

  EntryQueue queue(
    FutureOr<ReadResult> Function(String text, ParseContext ctx) answer, {
    String? key = 'k',
    Future<String> Function(String)? readPhoto,
  }) => EntryQueue(
    store: store,
    getKey: () async => key,
    readPhoto: readPhoto ?? (n) async => 'QUJD',
    onResult: (id, status) => results.add((id, status)),
    read: ({required key, required text, photoBase64, required ctx}) async {
      asked.add(text);
      return answer(text, ctx);
    },
  );

  Future<int> add(String text, {String? photo, String at = '2026-12-30T10:00:00'}) =>
      store.addEntry(rawText: text, photo: photo, createdAt: at);
  Future<Entry> entry(int id) async => (await store.getEntry(id))!;

  test('hasil jelas langsung disimpan', () async {
    final id = await add('indomaret 80k');
    await queue((_, ctx) => good(ctx)).process();
    expect((await entry(id)).status, EntryStatus.done);
    expect((await entry(id)).txs.single.amount, 80000);
    expect(results, [(id, EntryStatus.done)]);
  });

  test('hasil ragu masuk cek dulu', () async {
    final id = await add('indomaret cepek');
    await queue((_, ctx) => good(ctx)).process();
    final e = await entry(id);
    expect(e.status, EntryStatus.review);
    expect(e.drafts.single.amount, 80000);
    expect(results, [(id, EntryStatus.review)]);
  });

  for (final error in [ReadError.offline, ReadError.quota, ReadError.key]) {
    test('$error menghentikan antrean', () async {
      final a = await add('satu 80k');
      final b = await add('dua 80k');
      await queue((_, _) => ReadResult.failed(error)).process();
      expect(asked, ['satu 80k']);
      expect((await entry(a)).status, EntryStatus.pending);
      expect((await entry(a)).error, error);
      expect((await entry(b)).status, EntryStatus.pending);
      expect((await entry(b)).error, error);
    });
  }

  test('tanpa kunci tidak memanggil AI, dan semua yang nunggu tahu sebabnya', () async {
    final a = await add('satu 80k');
    final b = await add('dua 80k');
    await queue((_, ctx) => good(ctx), key: null).process();
    expect(asked, isEmpty);
    expect((await entry(a)).error, ReadError.key);
    expect((await entry(b)).error, ReadError.key);
  });

  test('server error lanjut ke berikutnya', () async {
    final a = await add('satu 80k');
    final b = await add('dua 80k');
    await queue((t, ctx) => t.startsWith('satu') ? const ReadResult.failed(ReadError.server) : good(ctx)).process();
    expect((await entry(a)).error, ReadError.server);
    expect((await entry(b)).status, EntryStatus.done);
  });

  test('jawaban rusak masuk cek dulu, tidak diulang terus', () async {
    final id = await add('satu 80k');
    final q = queue((_, _) => const ReadResult.failed(ReadError.badOutput));
    await q.process();
    await q.process();
    expect(asked, hasLength(1));
    expect((await entry(id)).reasons, [ReviewReason.unreadable]);
  });

  test('dihapus saat dibaca tidak muncul lagi', () async {
    final id = await add('indomaret 80k');
    await queue((_, ctx) async {
      await store.deleteEntry(id);
      return good(ctx);
    }).process();
    expect(await store.getEntry(id), isNull);
    expect((await store.monthSummary('2026-12')).expense, 0);
    expect(results, isEmpty);
  });

  test('diisi manual saat dibaca tidak ditimpa', () async {
    final id = await add('indomaret 80k');
    await queue((_, ctx) async {
      await store.saveEntry(id, [expense(12345)]);
      return good(ctx);
    }).process();
    expect((await entry(id)).txs.single.amount, 12345);
    expect(results, isEmpty);
  });

  test('yang dihapus saat antre tidak dikirim ke AI', () async {
    await add('satu 80k');
    final b = await add('dua 80k');
    await queue((_, ctx) async {
      await store.deleteEntry(b);
      return good(ctx);
    }).process();
    expect(asked, ['satu 80k']);
  });

  test('dua panggilan bersamaan memproses sekali', () async {
    await add('indomaret 80k');
    final q = queue((_, ctx) async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return good(ctx);
    });
    await Future.wait([q.process(), q.process(), q.process()]);
    expect(asked, hasLength(1));
    expect((await store.monthSummary('2026-12')).expense, 80000);
  });

  test('entry yang ditambah saat jalan ikut diproses', () async {
    final a = await add('satu 80k');
    int? b;
    late EntryQueue q;
    late Future<void> second;
    q = queue((t, ctx) async {
      if (b == null) {
        b = await add('dua 80k');
        second = q.process();
      }
      return good(ctx);
    });
    await q.process();
    await second;
    expect((await entry(a)).status, EntryStatus.done);
    expect((await entry(b!)).status, EntryStatus.done);
  });

  test('tanggal acuan memakai waktu ketik', () async {
    final id = await add('indomaret 80k', at: '2026-12-31T23:59:00');
    await queue((_, ctx) => good(ctx)).process();
    expect((await entry(id)).txs.single.date, '2026-12-31');
  });

  test('foto hilang masuk cek dulu', () async {
    final id = await add('', photo: 'a.jpg');
    await queue((_, ctx) => good(ctx), readPhoto: (_) => throw Exception('hilang')).process();
    expect(asked, isEmpty);
    expect((await entry(id)).reasons, [ReviewReason.unreadable]);
  });

  test('foto selalu masuk cek dulu', () async {
    final id = await add('', photo: 'a.jpg');
    await queue((_, ctx) => good(ctx)).process();
    expect((await entry(id)).reasons, [ReviewReason.photo]);
  });

  test('error database tidak membuat antrean macet', () async {
    final q = queue((_, ctx) => throw StateError('x'));
    await add('indomaret 80k');
    await expectLater(q.process(), throwsStateError);
    await expectLater(q.process(), throwsStateError);
    expect(asked, hasLength(2));
  });
}
