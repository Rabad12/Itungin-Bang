// Tes akurasi ke Gemini asli. Kunci dibaca dari env GEMINI_API_KEY.
//   dart run tool/eval_gemini.dart
// Foto struk: taruh di eval-private/, total di akhir nama file ("indomaret-80000.jpg").
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:itungin_bang/logic/gemini.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';

const _expense = ['Makan & minum', 'Jajan', 'Belanja', 'Transport', 'Tagihan', 'Hiburan', 'Kesehatan', 'Lainnya'];

final _ctx = ParseContext(
  createdDate: '2026-12-30',
  categories: [
    for (final (i, n) in _expense.indexed) Category(id: i, name: n, kind: TxType.expense, fallback: n == 'Lainnya'),
    const Category(id: 20, name: 'Gaji', kind: TxType.income),
    const Category(id: 21, name: 'Lainnya', kind: TxType.income, fallback: true),
  ],
  pots: const [
    Pot(id: 1, name: 'Liburan', balance: 9000000),
    Pot(id: 2, name: 'Dana Darurat', balance: 9000000),
  ],
  payments: const ['GoPay', 'BCA', 'Tunai'],
  remembered: const {},
);

String? _wrong(Tx t, Map<String, Object?> want) {
  String low(Object? s) => (s as String? ?? '').toLowerCase();
  if (t.type.name != want['type']) return 'jenis ${t.type.name}';
  if (t.amount != want['amount']) return 'nominal ${t.amount}';
  if (t.date != want['date']) return 'tanggal ${t.date}';
  if (want['moveTo'] != null) {
    final ok = low(t.payment) == low(want['payment']) && low(t.moveTo) == low(want['moveTo']);
    return ok ? null : 'pindah ${t.title}';
  }
  if (want['pot'] != null) return low(t.pot) == low(want['pot']) ? null : 'pos ${t.pot}';
  if (!low(t.name).contains(low(want['name']))) return 'nama ${t.name}';
  if (!(want['category']! as List).contains(t.category)) return 'kategori ${t.category}';
  if (want['payment'] != null && low(t.payment) != low(want['payment'])) return 'bayar ${t.payment}';
  return null;
}

Future<void> main() async {
  final key = Platform.environment['GEMINI_API_KEY'];
  if (key == null || key.isEmpty) {
    stderr.writeln('GEMINI_API_KEY belum diisi.');
    exit(2);
  }
  final client = http.Client();
  final times = <int>[];
  Future<ReadResult> ask(String text, [String? photo]) async {
    for (var tries = 0; ; tries++) {
      final watch = Stopwatch()..start();
      final r = await readWithGemini(client: client, key: key, text: text, photoBase64: photo, ctx: _ctx);
      if (r.error == ReadError.quota && tries < 3) {
        stdout.writeln('(jatah per menit habis, tunggu 20 detik)');
        await Future<void>.delayed(const Duration(seconds: 20));
        continue;
      }
      if (r.error == ReadError.quota || r.error == ReadError.key || r.error == ReadError.offline) {
        stdout.writeln('Berhenti: ${r.error!.name}');
        exit(3);
      }
      times.add(watch.elapsedMilliseconds);
      return r;
    }
  }

  final cases = jsonDecode(File('tool/eval_cases.json').readAsStringSync()) as List;
  var right = 0, silentWrong = 0, autoSaved = 0;
  for (final c in cases.cast<Map<String, Object?>>()) {
    final text = c['text']! as String;
    final want = (c['expect']! as List).cast<Map<String, Object?>>();
    final r = await ask(text);
    if (r.parsed == null) {
      stdout.writeln('SALAH  $text -> ${r.error}');
      continue;
    }
    final d = decide(text, false, r.parsed!, _ctx);
    final amounts = [for (final t in d.txs) t.amount];
    final wantAmounts = [for (final w in want) w['amount']];
    if (d.reasons.isEmpty) {
      autoSaved++;
      if (amounts.join(',') != wantAmounts.join(',')) silentWrong++;
    }
    final problem = d.txs.length != want.length
        ? '${d.txs.length} catatan'
        : [for (final (i, t) in d.txs.indexed) _wrong(t, want[i])].nonNulls.join('; ');
    if (problem.isEmpty) right++;
    stdout.writeln('${problem.isEmpty ? 'BENAR' : 'SALAH'}  $text ${[for (final x in d.reasons) x.name]} $problem');
  }
  stdout.writeln('\nKetikan benar: $right/${cases.length} (minimal ${cases.length - 2})');
  stdout.writeln('Langsung tersimpan: $autoSaved/${cases.length}');
  stdout.writeln('Nominal salah yang lolos: $silentWrong (harus 0)');

  final dir = Directory('eval-private');
  final photos = [
    if (dir.existsSync())
      for (final f in dir.listSync().whereType<File>())
        if (RegExp(r'(\d+)\.jpe?g$', caseSensitive: false).firstMatch(f.path) case final m?) (f, int.parse(m[1]!)),
  ];
  var totals = 0, unflagged = 0;
  for (final (file, want) in photos) {
    final r = await ask('', base64Encode(file.readAsBytesSync()));
    final d = r.parsed == null ? null : decide('', true, r.parsed!, _ctx);
    final txs = d?.txs ?? const <Tx>[];
    final total = txs.fold(0, (s, t) => s + t.amount);
    final items = txs.expand((t) => t.items);
    final sum = items.fold(0, (s, x) => s + x.price);
    if (total == want) totals++;
    if (items.isNotEmpty && sum != total && !d!.reasons.contains(ReviewReason.sumMismatch)) unflagged++;
    stdout.writeln(
      '${total == want ? 'BENAR' : 'SALAH'}  ${file.uri.pathSegments.last}: total $total, '
      '${items.length} barang, jumlah barang $sum',
    );
  }
  stdout.writeln('\nTotal struk benar: $totals/${photos.length} (minimal 8 dari 10)');
  stdout.writeln('Selisih yang tidak ditandai: $unflagged (harus 0)');
  stdout.writeln(
    'Waktu baca: rata-rata ${times.reduce((a, b) => a + b) ~/ times.length} ms, '
    'paling lama ${times.reduce((a, b) => a > b ? a : b)} ms',
  );
  client.close();
}
