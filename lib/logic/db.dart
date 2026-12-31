import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import 'gemini.dart';
import 'models.dart';
import 'parse.dart';

enum EntryStatus { pending, review, done }

/// Satu kali input user: ketikan atau foto, beserta hasilnya.
class Entry {
  const Entry({
    required this.id,
    required this.rawText,
    this.photo,
    required this.createdAt,
    required this.status,
    this.drafts = const [],
    this.reasons = const [],
    this.newCategories = const [],
    this.error,
    this.txs = const [],
  });

  final int id;
  final String rawText;

  /// Nama file foto, hanya selama belum disimpan.
  final String? photo;
  final String createdAt;
  final EntryStatus status;

  /// Hasil AI yang menunggu dicek.
  final List<Tx> drafts;
  final List<ReviewReason> reasons;
  final List<String> newCategories;
  final ReadError? error;

  /// Catatan yang sudah tersimpan.
  final List<Tx> txs;
}

/// Kesalahan yang pesannya siap ditampilkan ke user.
class DataError implements Exception {
  const DataError(this.message);

  final String message;

  @override
  String toString() => message;
}

const _expenseCategories = ['Makan & minum', 'Jajan', 'Belanja', 'Transport', 'Tagihan', 'Hiburan', 'Kesehatan'];
const _fallbackName = 'Lainnya';

Future<Database> openAppDb(DatabaseFactory factory, String path) => factory.openDatabase(
  path,
  options: OpenDatabaseOptions(
    version: 2,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onUpgrade: (db, _, _) async {
      await db.execute('ALTER TABLE transactions ADD COLUMN move_to TEXT');
      await db.execute(_createSources);
      await mergeCashNames(db);
      await db.execute(
        'INSERT OR IGNORE INTO sources (name) SELECT payment FROM transactions WHERE payment IS NOT NULL ORDER BY id',
      );
    },
    onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE categories (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL COLLATE NOCASE,
          kind TEXT NOT NULL,
          fallback INTEGER NOT NULL DEFAULT 0,
          UNIQUE (kind, name)
        )''');
      await db.execute('''
        CREATE TABLE pots (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL COLLATE NOCASE UNIQUE,
          target INTEGER
        )''');
      await db.execute('''
        CREATE TABLE entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          raw_text TEXT NOT NULL,
          photo TEXT,
          created_at TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'pending',
          drafts_json TEXT NOT NULL DEFAULT '[]',
          reasons_json TEXT NOT NULL DEFAULT '[]',
          new_categories_json TEXT NOT NULL DEFAULT '[]',
          error TEXT
        )''');
      await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY,
          entry_id INTEGER NOT NULL REFERENCES entries (id),
          type TEXT NOT NULL,
          name TEXT NOT NULL,
          amount INTEGER NOT NULL,
          date TEXT NOT NULL,
          category_id INTEGER REFERENCES categories (id),
          category_corrected INTEGER NOT NULL DEFAULT 0,
          payment TEXT,
          move_to TEXT,
          pot_id INTEGER REFERENCES pots (id)
        )''');
      await db.execute(_createSources);
      await db.execute('CREATE INDEX transactions_date ON transactions (date)');
      await db.execute('CREATE INDEX transactions_entry ON transactions (entry_id)');
      await db.execute('''
        CREATE TABLE items (
          id INTEGER PRIMARY KEY,
          transaction_id INTEGER NOT NULL REFERENCES transactions (id),
          name TEXT NOT NULL,
          price INTEGER NOT NULL,
          category_id INTEGER NOT NULL REFERENCES categories (id)
        )''');
      await db.execute('CREATE INDEX items_transaction ON items (transaction_id)');
      for (final (kind, names) in [
        (TxType.expense, _expenseCategories),
        (TxType.income, ['Gaji']),
      ]) {
        for (final name in [...names, _fallbackName]) {
          await db.insert('categories', {'name': name, 'kind': kind.name, 'fallback': name == _fallbackName ? 1 : 0});
        }
      }
    },
  ),
);

/// [opening] sudah disesuaikan supaya ditambah semua catatan hasilnya isi sekarang.
const _createSources = '''
  CREATE TABLE sources (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    opening INTEGER NOT NULL DEFAULT 0
  )''';

/// Isi sekarang dari sumber `s`.
const _balance = '''
  s.opening
  + COALESCE((
      SELECT SUM(CASE WHEN type IN ('income', 'withdraw') THEN amount ELSE -amount END)
      FROM transactions WHERE payment = s.name COLLATE NOCASE), 0)
  + COALESCE((SELECT SUM(amount) FROM transactions WHERE move_to = s.name COLLATE NOCASE), 0)''';

/// Merapikan catatan lama dan hasil impor yang masih memakai sebutan lain untuk tunai.
Future<void> mergeCashNames(DatabaseExecutor db) => db.rawUpdate(
  'UPDATE transactions SET payment = ? WHERE lower(payment) IN (${cashWords.map((_) => '?').join(', ')})',
  [cashName, ...cashWords],
);

/// Catatan yang membentuk satu batang grafik.
typedef Spending = ({int entryId, String name, String date, int amount});

/// Pengeluaran per kategori. Struk dibagi menurut barangnya, dan selisihnya
/// (diskon, pajak) masuk kategori utama struk.
const _spending = '''
  SELECT t.id AS tx_id, t.entry_id, t.date, i.category_id, i.price AS amount
  FROM items i JOIN transactions t ON t.id = i.transaction_id
  WHERE t.type = 'expense'
  UNION ALL
  SELECT t.id, t.entry_id, t.date, t.category_id,
    t.amount - COALESCE((SELECT SUM(price) FROM items WHERE transaction_id = t.id), 0)
  FROM transactions t
  WHERE t.type = 'expense'
''';

class Store {
  Store(this.db);

  final Database db;

  Future<int> addEntry({required String rawText, String? photo, required String createdAt}) =>
      db.insert('entries', {'raw_text': rawText, 'photo': photo, 'created_at': createdAt});

  Future<Entry?> getEntry(int id) async => (await _entries('WHERE e.id = ?', [id])).firstOrNull;

  /// Entry selesai ikut bulan tanggal catatannya, sisanya bulan saat diketik.
  Future<List<Entry>> listEntries(String month) => _entries(
    '''
    LEFT JOIN (
      SELECT entry_id, MAX(date) AS date FROM transactions WHERE date LIKE ?1 GROUP BY entry_id
    ) d ON d.entry_id = e.id
    WHERE d.date IS NOT NULL OR (e.status != 'done' AND e.created_at LIKE ?1)
    ORDER BY substr(COALESCE(d.date, e.created_at), 1, 10) DESC, e.id DESC''',
    ['$month-%'],
  );

  Future<List<Entry>> listPending() => _entries("WHERE e.status = 'pending' ORDER BY e.id");

  Future<List<Entry>> _entries(String rest, [List<Object?> args = const []]) async {
    final rows = await db.rawQuery('SELECT e.* FROM entries e $rest', args);
    if (rows.isEmpty) return [];
    final ids = rows.map((r) => r['id']).join(',');
    final txRows = await db.rawQuery('''
      SELECT t.*, c.name AS category, p.name AS pot
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN pots p ON p.id = t.pot_id
      WHERE t.entry_id IN ($ids) ORDER BY t.id''');
    final itemRows = await db.rawQuery('''
      SELECT i.*, c.name AS category FROM items i
      JOIN categories c ON c.id = i.category_id
      JOIN transactions t ON t.id = i.transaction_id
      WHERE t.entry_id IN ($ids) ORDER BY i.id''');
    return [
      for (final r in rows)
        Entry(
          id: r['id']! as int,
          rawText: r['raw_text']! as String,
          photo: r['photo'] as String?,
          createdAt: r['created_at']! as String,
          status: EntryStatus.values.byName(r['status']! as String),
          drafts: decodeDrafts(r['drafts_json']! as String),
          reasons: decodeReasons(r['reasons_json']! as String),
          newCategories: (jsonDecode(r['new_categories_json']! as String) as List).cast(),
          error: ReadError.values.asNameMap()[r['error']],
          txs: [
            for (final t in txRows)
              if (t['entry_id'] == r['id'])
                Tx(
                  type: TxType.values.byName(t['type']! as String),
                  name: t['name']! as String,
                  amount: t['amount']! as int,
                  date: t['date']! as String,
                  category: t['category'] as String?,
                  categoryCorrected: t['category_corrected'] == 1,
                  payment: t['payment'] as String?,
                  moveTo: t['move_to'] as String?,
                  pot: t['pot'] as String?,
                  items: [
                    for (final i in itemRows)
                      if (i['transaction_id'] == t['id'])
                        Item(name: i['name']! as String, price: i['price']! as int, category: i['category']! as String),
                  ],
                ),
          ],
        ),
    ];
  }

  /// False kalau entry sudah dihapus atau diisi manual.
  Future<bool> setReview(int id, Decision d) async =>
      await db.update(
        'entries',
        {
          'status': EntryStatus.review.name,
          'drafts_json': jsonEncode([for (final t in d.txs) t.toJson()]),
          'reasons_json': jsonEncode([for (final r in d.reasons) r.name]),
          'new_categories_json': jsonEncode(d.newCategories),
          'error': null,
        },
        where: "id = ? AND status = 'pending'",
        whereArgs: [id],
      ) >
      0;

  Future<void> setError(int id, ReadError error) =>
      db.update('entries', {'error': error.name}, where: "id = ? AND status = 'pending'", whereArgs: [id]);

  /// Untuk kegagalan yang menghentikan seluruh antrean, supaya tidak ada yang terlihat masih dibaca.
  Future<void> setPendingError(ReadError error) =>
      db.update('entries', {'error': error.name}, where: "status = 'pending'");

  /// Mengganti semua catatan milik entry ini.
  Future<bool> saveEntry(int id, List<Tx> txs, {bool onlyIfPending = false}) => db.transaction((txn) async {
    final updated = await txn.update(
      'entries',
      {
        'status': EntryStatus.done.name,
        'photo': null,
        'drafts_json': '[]',
        'reasons_json': '[]',
        'new_categories_json': '[]',
        'error': null,
      },
      where: onlyIfPending ? "id = ? AND status = 'pending'" : 'id = ?',
      whereArgs: [id],
    );
    if (updated == 0) return false;
    await _deleteTxs(txn, id);
    await _insertTxs(txn, id, txs);
    return true;
  });

  /// Diisi user sendiri, jadi langsung selesai tanpa lewat antrean AI.
  Future<int> addManual(List<Tx> txs, {required String createdAt}) => db.transaction((txn) async {
    final id = await txn.insert('entries', {'raw_text': '', 'created_at': createdAt, 'status': EntryStatus.done.name});
    await _insertTxs(txn, id, txs);
    return id;
  });

  Future<void> _insertTxs(Transaction txn, int id, List<Tx> txs) async {
    for (final t in txs) {
      final payment = cleanPayment(t.payment), moveTo = cleanPayment(t.moveTo);
      for (final name in [?payment, ?moveTo]) {
        await txn.rawInsert('INSERT OR IGNORE INTO sources (name) VALUES (?)', [name]);
      }
      final txId = await txn.insert('transactions', {
        'entry_id': id,
        'type': t.type.name,
        'name': t.name,
        'amount': t.amount,
        'date': t.date,
        'category_id': t.type.usesPot || t.type == TxType.move ? null : await _categoryId(txn, t.category, t.type),
        'category_corrected': t.categoryCorrected ? 1 : 0,
        'payment': payment,
        'move_to': moveTo,
        'pot_id': t.type.usesPot ? await _potId(txn, t.pot) : null,
      });
      for (final i in t.items) {
        await txn.insert('items', {
          'transaction_id': txId,
          'name': i.name,
          'price': i.price,
          'category_id': await _categoryId(txn, i.category, TxType.expense),
        });
      }
    }
  }

  Future<void> deleteEntry(int id) => db.transaction((txn) async {
    await _deleteTxs(txn, id);
    await txn.delete('entries', where: 'id = ?', whereArgs: [id]);
  });

  Future<void> _deleteTxs(Transaction txn, int entryId) async {
    await txn.delete(
      'items',
      where: 'transaction_id IN (SELECT id FROM transactions WHERE entry_id = ?)',
      whereArgs: [entryId],
    );
    await txn.delete('transactions', where: 'entry_id = ?', whereArgs: [entryId]);
  }

  Future<int> _categoryId(Transaction txn, String? name, TxType kind) async {
    final rows = await txn.query('categories', where: 'name = ? AND kind = ?', whereArgs: [name, kind.name]);
    if (rows.isEmpty) throw DataError('Kategori "${name ?? ''}" belum ada.');
    return rows.single['id']! as int;
  }

  Future<int> _potId(Transaction txn, String? name) async {
    final rows = await txn.query('pots', where: 'name = ?', whereArgs: [name]);
    if (rows.isEmpty) throw DataError('Pos "${name ?? ''}" belum ada.');
    return rows.single['id']! as int;
  }

  Future<ParseContext> parseContext(String createdAt) async {
    final corrected = await db.rawQuery('''
      SELECT t.name, c.name AS category FROM transactions t JOIN categories c ON c.id = t.category_id
      WHERE t.category_corrected = 1 ORDER BY t.id''');
    return ParseContext(
      createdDate: createdAt.substring(0, 10),
      categories: await listCategories(),
      pots: await listPots(),
      payments: [for (final s in await listSources()) s.name],
      remembered: {for (final r in corrected) (r['name']! as String).toLowerCase(): r['category']! as String},
    );
  }

  Future<({int income, int expense, int saved})> monthSummary(String month) async {
    final row = (await db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount END), 0) AS income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount END), 0) AS expense,
        COALESCE(SUM(CASE type WHEN 'save' THEN amount WHEN 'withdraw' THEN -amount END), 0) AS saved
      FROM transactions WHERE date LIKE ?''',
      ['$month-%'],
    )).single;
    return (income: row['income']! as int, expense: row['expense']! as int, saved: row['saved']! as int);
  }

  Future<List<({int id, String name, int total})>> categoryTotals(String month) async {
    final rows = await db.rawQuery(
      '''
      SELECT c.id, c.name, SUM(s.amount) AS total
      FROM ($_spending) s JOIN categories c ON c.id = s.category_id
      WHERE s.date LIKE ? GROUP BY c.id HAVING total != 0 ORDER BY total DESC''',
      ['$month-%'],
    );
    return [for (final r in rows) (id: r['id']! as int, name: r['name']! as String, total: r['total']! as int)];
  }

  /// Untuk struk, [Spending.amount] hanya bagian yang masuk kategori ini.
  Future<List<Spending>> categorySpending(String month, int categoryId) async => _spendings(
    await db.rawQuery(
      '''
      SELECT t.entry_id, t.name, t.date, SUM(s.amount) AS total
      FROM ($_spending) s JOIN transactions t ON t.id = s.tx_id
      WHERE s.category_id = ? AND s.date LIKE ?
      GROUP BY t.id HAVING total != 0 ORDER BY t.date DESC, t.id DESC''',
      [categoryId, '$month-%'],
    ),
  );

  /// Id-nya cara bayar huruf kecil, kosong kalau tidak disebut.
  Future<List<({String id, String name, int total})>> paymentTotals(
    String month, {
    TxType type = TxType.expense,
  }) async {
    // Dengan MAX(id), SQLite mengambil ejaan dari catatan terbaru.
    final rows = await db.rawQuery(
      '''
      SELECT lower(COALESCE(payment, '')) AS key, payment, SUM(amount) AS total, MAX(id)
      FROM transactions WHERE type = ? AND date LIKE ?
      GROUP BY key ORDER BY total DESC''',
      [type.name, '$month-%'],
    );
    return [
      for (final r in rows)
        (id: r['key']! as String, name: r['payment'] as String? ?? 'Ga disebut', total: r['total']! as int),
    ];
  }

  Future<List<Spending>> paymentSpending(String month, String id, {TxType type = TxType.expense}) async => _spendings(
    await db.rawQuery(
      '''
      SELECT entry_id, name, date, amount AS total FROM transactions
      WHERE type = ? AND lower(COALESCE(payment, '')) = ? AND date LIKE ?
      ORDER BY date DESC, id DESC''',
      [type.name, id, '$month-%'],
    ),
  );

  List<Spending> _spendings(List<Map<String, Object?>> rows) => [
    for (final r in rows)
      (
        entryId: r['entry_id']! as int,
        name: r['name']! as String,
        date: r['date']! as String,
        amount: r['total']! as int,
      ),
  ];

  Future<List<({String month, int income, int expense})>> monthlyTrend(String endMonth, int months) async {
    final end = DateTime.parse('$endMonth-01');
    final result = <({String month, int income, int expense})>[];
    for (var i = months - 1; i >= 0; i--) {
      final month = DateTime(end.year, end.month - i).toIso8601String().substring(0, 7);
      final s = await monthSummary(month);
      result.add((month: month, income: s.income, expense: s.expense));
    }
    return result;
  }

  Future<List<Category>> listCategories() async => [
    for (final r in await db.query('categories', orderBy: 'kind, fallback, id'))
      Category(
        id: r['id']! as int,
        name: r['name']! as String,
        kind: TxType.values.byName(r['kind']! as String),
        fallback: r['fallback'] == 1,
      ),
  ];

  Future<int> addCategory(String name, TxType kind) =>
      _unique('Kategori', name, (n) => db.insert('categories', {'name': n, 'kind': kind.name}));

  Future<void> renameCategory(int id, String name) async {
    final changed = await _unique(
      'Kategori',
      name,
      (n) => db.update('categories', {'name': n}, where: 'id = ? AND fallback = 0', whereArgs: [id]),
    );
    if (changed == 0) throw const DataError('Kategori Lainnya tidak bisa diganti namanya.');
  }

  Future<void> deleteCategory(int id) => db.transaction((txn) async {
    final row = (await txn.query('categories', where: 'id = ?', whereArgs: [id])).single;
    if (row['fallback'] == 1) throw const DataError('Kategori Lainnya tidak bisa dihapus.');
    final fallback = (await txn.query(
      'categories',
      where: 'kind = ? AND fallback = 1',
      whereArgs: [row['kind']],
    )).single['id'];
    for (final table in ['transactions', 'items']) {
      await txn.update(table, {'category_id': fallback}, where: 'category_id = ?', whereArgs: [id]);
    }
    await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
  });

  Future<List<Pot>> listPots() async => [
    for (final r in await db.rawQuery('''
      SELECT p.*, COALESCE(SUM(CASE t.type WHEN 'save' THEN t.amount ELSE -t.amount END), 0) AS balance
      FROM pots p LEFT JOIN transactions t ON t.pot_id = p.id GROUP BY p.id ORDER BY p.id'''))
      Pot(id: r['id']! as int, name: r['name']! as String, target: r['target'] as int?, balance: r['balance']! as int),
  ];

  Future<int> savePot({int? id, required String name, int? target}) => _unique('Pos', name, (n) async {
    final values = {'name': n, 'target': target};
    if (id == null) return db.insert('pots', values);
    await db.transaction((txn) async {
      await txn.update('pots', values, where: 'id = ?', whereArgs: [id]);
      await txn.update('transactions', {'name': n}, where: 'pot_id = ?', whereArgs: [id]);
    });
    return id;
  });

  Future<void> deletePot(int id) async {
    if ((await listPots()).any((p) => p.id == id && p.balance != 0)) {
      throw const DataError('Pos ini masih ada isinya. Ambil dulu sampai kosong.');
    }
    await db.transaction((txn) async {
      await txn.update('transactions', {'pot_id': null}, where: 'pot_id = ?', whereArgs: [id]);
      await txn.delete('pots', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<({int entryId, String date, TxType type, int amount})>> potHistory(int id) async => [
    for (final r in await db.query('transactions', where: 'pot_id = ?', whereArgs: [id], orderBy: 'date DESC, id DESC'))
      (
        entryId: r['entry_id']! as int,
        date: r['date']! as String,
        type: TxType.values.byName(r['type']! as String),
        amount: r['amount']! as int,
      ),
  ];

  Future<List<Source>> listSources() async => [
    for (final r in await db.rawQuery('SELECT s.id, s.name, $_balance AS balance FROM sources s ORDER BY s.id'))
      Source(id: r['id']! as int, name: r['name']! as String, balance: r['balance']! as int),
  ];

  /// [balance] adalah isi sekarang. Catatan sesudahnya dihitung dari situ.
  Future<int> saveSource({int? id, required String name, required int balance}) => _unique(
    'Sumber',
    name,
    (typed) => db.transaction((txn) async {
      final n = cleanPayment(typed)!;
      final int saved;
      if (id == null) {
        saved = await txn.insert('sources', {'name': n});
      } else {
        saved = id;
        final old = (await txn.query('sources', where: 'id = ?', whereArgs: [id])).single['name'];
        await txn.update('sources', {'name': n}, where: 'id = ?', whereArgs: [id]);
        for (final column in ['payment', 'move_to']) {
          await txn.update('transactions', {column: n}, where: '$column = ? COLLATE NOCASE', whereArgs: [old]);
        }
      }
      final now = (await txn.rawQuery('SELECT $_balance AS balance FROM sources s WHERE s.id = ?', [saved])).single;
      await txn.rawUpdate('UPDATE sources SET opening = opening + ? WHERE id = ?', [
        balance - (now['balance']! as int),
        saved,
      ]);
      return saved;
    }),
  );

  /// Catatannya tetap ada. Kalau namanya dipakai lagi, sumbernya muncul lagi.
  Future<void> deleteSource(int id) => db.delete('sources', where: 'id = ?', whereArgs: [id]);

  Future<int> _unique(String what, String name, Future<int> Function(String name) write) async {
    final n = name.trim();
    if (n.isEmpty) throw DataError('$what harus punya nama.');
    try {
      return await write(n);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DataError('$what "$n" sudah ada.');
      rethrow;
    }
  }
}

List<Tx> decodeDrafts(String json) => [
  for (final t in jsonDecode(json) as List) Tx.fromJson(t as Map<String, Object?>),
];

List<ReviewReason> decodeReasons(String json) => [
  for (final r in jsonDecode(json) as List) ReviewReason.values.byName(r as String),
];
