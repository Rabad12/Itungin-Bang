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
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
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
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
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
    expect(find.text('Masuk ke mana'), findsOneWidget);
  });

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> addSource(WidgetTester tester, String name, String balance) async {
    await tap(tester, find.text('Tambah sumber'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama'), name);
    await tester.enterText(find.widgetWithText(TextFormField, 'Isi sekarang'), balance);
    await tap(tester, find.text('Simpan'));
  }

  Future<Map<String, int>> balances() async => {for (final s in await store.listSources()) s.name: s.balance};

  testWidgets('uang: tambah sumber, ikut catatan, samakan, dan hapus', (tester) async {
    await start(tester);
    await tap(tester, find.text('Uang'));
    expect(find.textContaining('Belum ada sumber uang'), findsOneWidget);
    await addSource(tester, 'Jago', '2900000');
    await addSource(tester, 'GoPay', '');
    expect(find.text('2.900.000'), findsNWidgets(2));
    await addSource(tester, 'jago', '1');
    expect(find.text('Sumber "jago" sudah ada.'), findsOneWidget);
    await tap(tester, find.text('Ga jadi'));

    await tap(tester, find.text('Catet'));
    await type(tester, 'indomaret 80K gopay');
    await tap(tester, find.text('Uang'));
    expect(find.text('-80.000'), findsOneWidget);
    expect(find.text('2.820.000'), findsOneWidget);

    await tap(tester, find.text('GoPay'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Isi sekarang'), '160000');
    await tap(tester, find.text('Simpan'));
    expect(find.text('3.060.000'), findsOneWidget);
    await tap(tester, find.text('GoPay'));
    await tap(tester, find.text('Hapus'));
    expect(find.text('Hapus GoPay?'), findsOneWidget);
    await tap(tester, find.text('Hapus').last);
    expect(await balances(), {'Jago': 2900000});
    expect(await entries(), hasLength(1));
  });

  testWidgets('pindah uang lewat form', (tester) async {
    await start(tester);
    await store.saveSource(name: 'Jago', balance: 2900000);
    await store.saveSource(name: 'GoPay', balance: 160000);
    await type(tester, 'indomaret 80K gopay');
    await tap(tester, find.text('Uang'));
    await tap(tester, find.text('Pindah uang'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Nominal'), '100000');
    await tap(tester, find.text('Simpan'));
    expect(find.text('Pilih uangnya dari mana dan ke mana.'), findsOneWidget);
    await tap(tester, find.byType(DropdownButtonFormField<String>).first);
    await tap(tester, find.text('Jago').last);
    await tap(tester, find.byType(DropdownButtonFormField<String>).last);
    await tap(tester, find.text('GoPay').last);
    await tap(tester, find.text('Simpan'));
    expect(await balances(), {'Jago': 2800000, 'GoPay': 180000});
    await tap(tester, find.text('Catet'));
    expect(find.text('Jago → GoPay'), findsOneWidget);
    expect(find.text('100.000'), findsOneWidget);
  });

  testWidgets('pindah uang yang diketik langsung kesimpen', (tester) async {
    answer = (_, ctx) => ReadResult.ok([
      ParsedTx(
        type: TxType.move,
        name: 'x',
        amount: 100000,
        date: ctx.createdDate,
        payment: 'jago',
        moveTo: 'gopay', //
      ),
    ]);
    await start(tester);
    await store.saveSource(name: 'Jago', balance: 2900000);
    await store.saveSource(name: 'GoPay', balance: 160000);
    await type(tester, 'tf ke gopay dari jago 100rb');
    expect(find.text('Kesimpen: Jago → GoPay 100.000 · Pindah uang'), findsOneWidget);
    expect(await balances(), {'Jago': 2800000, 'GoPay': 260000});
  });

  testWidgets('sumber di form: pilihan, bikin baru, dan yang sudah dihapus tetap kelihatan', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester);
    await type(tester, 'indomaret 80K gopay');
    await store.deleteSource((await store.listSources()).single.id);
    await tap(tester, find.text('-80.000'));
    expect(find.text('GoPay'), findsOneWidget);
    await tap(tester, find.text('GoPay'));
    expect(find.text('Ga disebut'), findsOneWidget);
    await tap(tester, find.text('Ga disebut'));
    await tap(tester, find.text('Tambah sumber baru'));
    await tester.enterText(find.widgetWithText(TextField, 'Nama baru'), 'dompet');
    await tap(tester, find.text('Bikin'));
    await tap(tester, find.text('Simpan'));
    expect(await balances(), {'Tunai': -80000});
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
    await tap(tester, find.text('Uang'));
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('GoPay'));
    expect(find.text('Isi sekarang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
