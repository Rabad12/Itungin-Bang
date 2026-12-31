import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/app.dart';
import 'package:itungin_bang/logic/db.dart';
import 'package:itungin_bang/logic/gemini.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:itungin_bang/logic/parse.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  late Store store;
  late String? key;
  late ReadResult Function(String text, ParseContext ctx) answer;

  ParsedTx parsed(ParseContext ctx, {int amount = 80000, String name = 'Indomaret', String? typed}) => ParsedTx(
    type: TxType.expense,
    name: name,
    amount: amount,
    date: ctx.createdDate,
    category: 'Belanja',
    typedCategory: typed,
    payment: 'GoPay',
  );

  Future<void> start(WidgetTester tester) async {
    store = Store(await openTestDb());
    addTearDown(store.db.close);
    final services = Services(
      store: store,
      loadKey: () async => key,
      saveKey: (k) async => key = k,
      read: ({required key, required text, photoBase64, required ctx}) async => answer(text, ctx),
    );
    await tester.pumpWidget(App(services: services));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('Catat'));
    await tester.pumpAndSettle();
  }

  Future<List<Entry>> entries() => store.listEntries(DateTime.now().toIso8601String().substring(0, 7));

  setUp(() {
    key = 'k';
    answer = (_, ctx) => ReadResult.ok([parsed(ctx)]);
  });

  testWidgets('ketik, kesimpen, lalu Batal', (tester) async {
    await start(tester);
    expect(find.textContaining('indomaret 80K gopay'), findsWidgets);
    await type(tester, 'indomaret 80K gopay');
    expect(find.text('Kesimpen: Indomaret 80.000 · Belanja'), findsOneWidget);
    expect(find.text('-80.000'), findsOneWidget);
    expect(find.text('Belanja · GoPay'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.text('-80.000'), findsNothing);
    expect(await entries(), isEmpty);
  });

  testWidgets('tombol Batal hilang sendiri setelah 6 detik', (tester) async {
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Batal'), findsNothing);
    expect(find.text('-80.000'), findsOneWidget);
  });

  testWidgets('yang ragu dicek dulu, belum dihitung, lalu disimpan', (tester) async {
    answer = (_, ctx) => ReadResult.ok([parsed(ctx, amount: 100000, name: 'Makan')]);
    await start(tester);
    await type(tester, 'makan cepek');
    expect(find.text('Cek dulu'), findsOneWidget);
    expect((await store.monthSummary(DateTime.now().toIso8601String().substring(0, 7))).expense, 0);
    await tester.tap(find.text('Cek dulu'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nominalnya beda dari yang lo ketik.'), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('-100.000'), findsOneWidget);
    expect(find.text('Cek dulu'), findsNothing);
  });

  testWidgets('tanpa kunci diarahkan ke Pengaturan, dan bisa diisi manual', (tester) async {
    key = null;
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    expect(find.text('Kunci Gemini belum bener'), findsOneWidget);
    await tester.tap(find.text('Kunci Gemini belum bener'));
    await tester.pumpAndSettle();
    expect(find.text('Buka Pengaturan'), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Isi nominalnya dulu.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nominal'), '80000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama'), 'Indomaret');
    await tester.pump();
    expect(find.text('80.000'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jajan').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect((await entries()).single.txs.single.category, 'Jajan');
  });

  testWidgets('pasang kunci dari pengingat, lalu yang nunggu langsung kebaca', (tester) async {
    key = null;
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    await type(tester, 'indomaret 80K gopay');
    expect(find.text('Lagi dibaca AI'), findsNothing);
    expect(find.text('Kunci Gemini belum bener'), findsNWidgets(2));
    await tester.tap(find.text('Pasang kunci'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kunci-baru');
    await tester.tap(find.text('Tes dan simpan'));
    await tester.pumpAndSettle();
    expect(key, 'kunci-baru');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Pasang kunci'), findsNothing);
    expect(find.text('-80.000'), findsNWidgets(2));
  });

  testWidgets('hapus kunci memunculkan pengingat lagi', (tester) async {
    await start(tester);
    expect(find.text('Pasang kunci'), findsNothing);
    await tester.tap(find.byTooltip('Pengaturan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus kunci'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Pasang kunci'), findsOneWidget);
  });

  testWidgets('kategori baru bisa dibuat dari layar cek', (tester) async {
    answer = (_, ctx) => ReadResult.ok([parsed(ctx, amount: 100000, name: 'Guardian', typed: 'skincare')]);
    await start(tester);
    await type(tester, 'skincare guardian 100k');
    await tester.tap(find.text('Cek dulu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bikin kategori Skincare'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect((await entries()).single.txs.single.category, 'Skincare');
  });

  testWidgets('tombol + mengisi sendiri tanpa AI dan tanpa kunci', (tester) async {
    key = null;
    answer = (_, _) => fail('AI tidak boleh dipanggil');
    await start(tester);
    await tester.tap(find.byTooltip('Isi sendiri'));
    await tester.pumpAndSettle();
    expect(find.text('Tambah catetan'), findsWidgets);
    expect(find.byTooltip('Hapus catetan'), findsNothing);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nominal'), '80000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama'), 'Indomaret');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jajan').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('-80.000'), findsOneWidget);
    expect(find.text('Kesimpen: Indomaret 80.000 · Jajan'), findsOneWidget);
    expect(await store.listPending(), isEmpty);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(await entries(), isEmpty);
  });

  testWidgets('keluar dari form tanpa simpan tidak meninggalkan catetan', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('Isi sendiri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Isi nominalnya dulu.'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(await entries(), isEmpty);
  });

  testWidgets('nabung sendiri bisa bikin pos baru', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('Isi sendiri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nabung'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nominal'), '500000');
    await tester.tap(find.text('Bikin pos baru'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nama baru'), 'Liburan');
    await tester.tap(find.text('Bikin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect((await store.listPots()).single.balance, 500000);
  });

  testWidgets('hapus minta konfirmasi', (tester) async {
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    await tester.tap(find.text('-80.000'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hapus catetan'));
    await tester.pumpAndSettle();
    expect(await entries(), hasLength(1));
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(await entries(), isEmpty);
  });

  testWidgets('grafik: kategori, sumber, tren, dan ketuk untuk daftarnya', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester);
    await tester.tap(find.text('Grafik'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada pengeluaran di bulan ini.'), findsOneWidget);

    final today = DateTime.now().toIso8601String().substring(0, 10);
    await store.addManual([
      expense(75000, date: today),
      expense(25000, name: 'Kopi', category: 'Jajan', payment: 'dompet', date: today),
      income(500000, date: today),
    ], createdAt: '${today}T10:00:00');
    await tester.tap(find.text('Catet'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bulan sebelumnya'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bulan berikutnya'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grafik'));
    await tester.pumpAndSettle();
    expect(find.text('Per kategori'), findsOneWidget);
    expect(find.text('Keluar dari mana'), findsOneWidget);
    expect(find.text('Masuk ke mana'), findsOneWidget);
    expect(find.text('BCA'), findsOneWidget);
    expect(find.text('Masuk vs keluar'), findsOneWidget);
    expect(find.text('75%'), findsNWidgets(2));
    expect(find.text('Tunai'), findsOneWidget);
    expect(find.text('500.000'), findsNWidgets(2));
    await tester.tap(find.text('Tunai'));
    await tester.pumpAndSettle();
    expect(find.text('Kopi'), findsOneWidget);
    expect(find.text('Indomaret'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BCA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gaji'));
    await tester.pumpAndSettle();
    expect(find.text('Edit catetan'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(find.text('Masuk ke mana (boleh kosong)'), findsOneWidget);
  });

  testWidgets('layar tetap muat di HP kecil dengan huruf besar', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Indomaret'));
    await tester.pumpAndSettle();
    expect(find.text('Edit catetan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grafik'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
