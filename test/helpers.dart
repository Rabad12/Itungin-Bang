import 'package:itungin_bang/logic/db.dart';
import 'package:itungin_bang/logic/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> openTestDb() {
  sqfliteFfiInit();
  return openAppDb(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
}

Tx expense(
  int amount, {
  String name = 'Indomaret',
  String category = 'Belanja',
  String date = '2026-12-30',
  String? payment = 'GoPay',
  bool corrected = false,
  List<Item> items = const [],
}) => Tx(
  type: TxType.expense,
  name: name,
  amount: amount,
  date: date,
  category: category,
  categoryCorrected: corrected,
  payment: payment,
  items: items,
);

Tx income(int amount, {String date = '2026-12-30'}) =>
    Tx(type: TxType.income, name: 'Gaji', amount: amount, date: date, category: 'Gaji', payment: 'BCA');

Tx potTx(TxType type, int amount, {String pot = 'Liburan', String date = '2026-12-30'}) =>
    Tx(type: type, name: pot, amount: amount, date: date, pot: pot);

Tx move(int amount, {String? from = 'Jago', String? to = 'GoPay', String date = '2026-12-30'}) =>
    Tx(type: TxType.move, name: 'Pindah uang', amount: amount, date: date, payment: from, moveTo: to);

/// Tambah entry lalu langsung simpan, seperti hasil baca yang jelas.
Future<int> addSaved(Store store, List<Tx> txs, {String createdAt = '2026-12-30T10:00:00'}) async {
  final id = await store.addEntry(rawText: 'x', createdAt: createdAt);
  await store.saveEntry(id, txs);
  return id;
}
