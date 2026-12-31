import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:itungin_bang/logic/gemini.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';

const secret = 'kunci-rahasia-123';

const context = ParseContext(
  createdDate: '2026-12-30',
  categories: [
    Category(id: 1, name: 'Belanja', kind: TxType.expense),
    Category(id: 2, name: 'Lainnya', kind: TxType.expense, fallback: true),
    Category(id: 3, name: 'Lainnya', kind: TxType.income, fallback: true),
  ],
  pots: [Pot(id: 1, name: 'Liburan', balance: 987654)],
  payments: ['GoPay'],
  remembered: {'warung-ingatan': 'Belanja'},
);

final okText = jsonEncode({
  'transactions': [
    {
      'type': 'expense',
      'name': 'Indomaret',
      'amount': 80000,
      'date': '2026-12-30',
      'category': 'Belanja',
      'typedCategory': '',
      'payment': 'GoPay',
      'pot': '',
      'unsure': false,
      'items': <Object>[],
    },
  ],
});

String reply(String text, {String status = 'completed'}) => jsonEncode({
  'status': status,
  'steps': [
    {
      'type': 'thought',
      'content': [
        {'type': 'text', 'text': 'bukan jawaban'},
      ],
    },
    {
      'type': 'model_output',
      'content': [
        {'type': 'text', 'text': text},
      ],
    },
  ],
});

Future<ReadResult> read(MockClientHandler handler, {String? photo, String text = 'indomaret 80K gopay'}) =>
    readWithGemini(client: MockClient(handler), key: secret, text: text, photoBase64: photo, ctx: context);

void main() {
  test('jawaban normal dibaca dari model_output', () async {
    final r = await read((_) async => http.Response(reply(okText), 200));
    expect(r.error, isNull);
    expect(r.parsed!.single.name, 'Indomaret');
  });

  test('permintaan aman: alamat, kunci, dan store', () async {
    late http.Request sent;
    await read((req) async {
      sent = req;
      return http.Response(reply(okText), 200);
    });
    expect(sent.url.toString(), 'https://generativelanguage.googleapis.com/v1beta/interactions');
    expect(sent.headers['x-goog-api-key'], secret);
    expect(sent.body, isNot(contains(secret)));
    final body = jsonDecode(sent.body) as Map<String, Object?>;
    expect(body['store'], false);
    expect(body['model'], model);
    final format = body['response_format'] as Map<String, Object?>;
    expect(format['type'], 'text');
    expect(format['mime_type'], 'application/json');
    expect(format['schema'], isA<Map<String, Object?>>());
  });

  test('AI bisa menjawab pindah uang', () async {
    late http.Request sent;
    await read((req) async {
      sent = req;
      return http.Response(reply(okText), 200);
    });
    final body = jsonDecode(sent.body) as Map<String, Object?>;
    final schema = jsonEncode((body['response_format'] as Map)['schema']);
    expect(schema, allOf(contains('"move"'), contains('"moveTo"')));
  });

  test('saldo pos dan ingatan kategori tidak dikirim', () async {
    late String body;
    await read((req) async {
      body = req.body;
      return http.Response(reply(okText), 200);
    });
    expect(body, contains('Liburan'));
    expect(body, contains('2026-12-30'));
    expect(body, isNot(contains('987654')));
    expect(body, isNot(contains('warung-ingatan')));
  });

  test('foto dikirim sebagai gambar jpeg', () async {
    late Map<String, Object?> body;
    await read(
      (req) async {
        body = jsonDecode(req.body) as Map<String, Object?>;
        return http.Response(reply(okText), 200);
      },
      photo: 'QUJD',
      text: '',
    );
    expect(body['input'], contains(equals({'type': 'image', 'data': 'QUJD', 'mime_type': 'image/jpeg'})));
  });

  test('huruf non-latin tidak rusak', () async {
    final text = okText.replaceAll('Indomaret', 'Kopi Tuku ☕ é');
    final r = await read((_) async => http.Response.bytes(utf8.encode(reply(text)), 200));
    expect(r.parsed!.single.name, 'Kopi Tuku ☕ é');
  });

  final failures = <String, (MockClientHandler, ReadError)>{
    'jaringan putus': ((_) async => throw const SocketException('x'), ReadError.offline),
    'client error': ((_) async => throw http.ClientException('x'), ReadError.offline),
    'jatah habis': ((_) async => http.Response('{}', 429), ReadError.quota),
    '401': ((_) async => http.Response('{}', 401), ReadError.key),
    '403': ((_) async => http.Response('{}', 403), ReadError.key),
    '400 kunci salah': (
      (_) async => http.Response('{"error":{"details":[{"reason":"API_KEY_INVALID"}]}}', 400),
      ReadError.key,
    ),
    '400 lain': ((_) async => http.Response('{"error":{}}', 400), ReadError.server),
    '500': ((_) async => http.Response('oops', 500), ReadError.server),
    'belum selesai': ((_) async => http.Response(reply(okText, status: 'incomplete'), 200), ReadError.badOutput),
    'bukan json': ((_) async => http.Response(reply('halo'), 200), ReadError.badOutput),
    'bentuk salah': ((_) async => http.Response(reply('{"transactions":[{}]}'), 200), ReadError.badOutput),
    'balasan rusak': ((_) async => http.Response('<html>', 200), ReadError.badOutput),
  };
  failures.forEach((name, c) {
    test('gagal: $name', () async {
      final r = await read(c.$1);
      expect(r.error, c.$2);
      expect(r.parsed, isNull);
    });
  });

  testWidgets('lewat 30 detik dianggap offline', (tester) async {
    ReadResult? result;
    unawaited(read((_) => Completer<http.Response>().future).then((r) => result = r));
    await tester.pump(const Duration(seconds: 29));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(result?.error, ReadError.offline);
  });

  test('testKey', () async {
    Reader answering(String body, int status) =>
        ({required key, required text, photoBase64, required ctx}) => readWithGemini(
          client: MockClient((_) async => http.Response(body, status)),
          key: key,
          text: text,
          ctx: ctx,
        );
    expect(await testKey(answering(reply(okText), 200), secret), isNull);
    expect(await testKey(answering('{}', 403), secret), ReadError.key);
  });
}
