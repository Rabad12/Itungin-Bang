import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import 'db.dart';
import 'gemini.dart';
import 'models.dart';
import 'parse.dart';

class Backup {
  const Backup(this.data, this.entryCount);

  final Map<String, Object?> data;
  final int entryCount;
}

const _app = 'itungin-bang';
const _version = 1;

typedef _Check = bool Function(Object? v);

bool _isInt(Object? v) => v is int;
bool _isText(Object? v) => v is String;
bool _isFlag(Object? v) => v == 0 || v == 1;
_Check _orNull(_Check check) =>
    (v) => v == null || check(v);
_Check _oneOf(Iterable<Enum> values) =>
    (v) => values.any((e) => e.name == v);
_Check _decodes(Object? Function(String) decode) => (v) {
  if (v is! String) return false;
  try {
    decode(v);
    return true;
  } on Object {
    return false;
  }
};

/// Induk lebih dulu dari anak, supaya bisa diisi berurutan.
final Map<String, Map<String, _Check>> _tables = {
  'categories': {
    'id': _isInt,
    'name': _isText,
    'kind': _oneOf([TxType.expense, TxType.income]),
    'fallback': _isFlag,
  },
  'pots': {'id': _isInt, 'name': _isText, 'target': _orNull(_isInt)},
  'sources': {'id': _isInt, 'name': _isText, 'opening': _isInt},
  'entries': {
    'id': _isInt,
    'raw_text': _isText,
    'photo': (v) => v == null,
    'created_at': (v) => v is String && DateTime.tryParse(v) != null,
    'status': _oneOf(EntryStatus.values),
    'drafts_json': _decodes(decodeDrafts),
    'reasons_json': _decodes(decodeReasons),
    'new_categories_json': _decodes((s) => List<String>.from(jsonDecode(s) as List)),
    'error': _orNull(_oneOf(ReadError.values)),
  },
  'transactions': {
    'id': _isInt,
    'entry_id': _isInt,
    'type': _oneOf(TxType.values),
    'name': _isText,
    'amount': (v) => v is int && v > 0,
    'date': (v) => v is String && isRealDate(v),
    'category_id': _orNull(_isInt),
    'category_corrected': _isFlag,
    'payment': _orNull(_isText),
    'move_to': _orNull(_isText),
    'pot_id': _orNull(_isInt),
  },
  'items': {'id': _isInt, 'transaction_id': _isInt, 'name': _isText, 'price': _isInt, 'category_id': _isInt},
};

/// (tabel, kolom, tabel yang ditunjuk)
const _links = [
  ('transactions', 'entry_id', 'entries'),
  ('transactions', 'category_id', 'categories'),
  ('transactions', 'pot_id', 'pots'),
  ('items', 'transaction_id', 'transactions'),
  ('items', 'category_id', 'categories'),
];

/// Foto yang belum selesai tidak ikut, karena filenya hanya ada di HP ini.
Future<String> exportData(Database db, String now) => db.transaction((txn) async {
  return jsonEncode({
    'app': _app,
    'version': _version,
    'exportedAt': now,
    for (final table in _tables.keys)
      table: await txn.query(table, where: table == 'entries' ? 'photo IS NULL' : null, orderBy: 'id'),
  });
});

Backup checkBackup(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const DataError('File ini bukan backup Itungin Bang.');
  }
  if (json is! Map<String, Object?> || json['app'] != _app) {
    throw const DataError('File ini bukan backup Itungin Bang.');
  }
  if (json['version'] != _version) {
    throw const DataError('Backup ini dari versi aplikasi yang lain. Update aplikasinya dulu.');
  }
  const broken = DataError('File backup ini rusak, jadi ga bisa dipake.');
  final ids = <String, Set<Object?>>{};
  for (final MapEntry(key: table, value: columns) in _tables.entries) {
    final rows = json[table];
    if (rows is! List) throw broken;
    for (final row in rows) {
      if (row is! Map<String, Object?> || row.length != columns.length) throw broken;
      for (final MapEntry(key: column, value: check) in columns.entries) {
        if (!row.containsKey(column) || !check(row[column])) throw broken;
      }
    }
    ids[table] = {for (final row in rows) (row as Map)['id']};
  }
  List<Map<String, Object?>> rows(String table) => (json as Map)[table].cast<Map<String, Object?>>().toList();
  for (final (table, column, target) in _links) {
    for (final row in rows(table)) {
      if (row[column] != null && !ids[target]!.contains(row[column])) throw broken;
    }
  }
  for (final kind in [TxType.expense, TxType.income]) {
    if (rows('categories').where((c) => c['kind'] == kind.name && c['fallback'] == 1).length != 1) throw broken;
  }
  return Backup(json, ids['entries']!.length);
}

/// Mengganti semua data. Kalau gagal di tengah, data lama tetap utuh.
Future<void> importData(Database db, Backup backup) => db.transaction((txn) async {
  for (final table in _tables.keys.toList().reversed) {
    await txn.delete(table);
  }
  for (final table in _tables.keys) {
    for (final row in backup.data[table]! as List) {
      await txn.insert(table, row as Map<String, Object?>);
    }
  }
  await mergeCashNames(txn);
});
