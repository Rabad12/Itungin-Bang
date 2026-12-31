import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/amount.dart';
import '../logic/dates.dart';
import '../logic/db.dart';
import '../logic/form.dart';
import '../logic/gemini.dart';
import '../logic/models.dart';
import '../logic/parse.dart';
import 'settings_screen.dart';

/// Satu form untuk mengedit, mengecek hasil AI, dan mengisi manual.
class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key, required this.services, this.entryId});

  final Services services;

  /// Null untuk catatan baru yang diisi sendiri.
  final int? entryId;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _Draft {
  _Draft(this.tx, {this.before}) : items = [for (final i in tx.items) _ItemDraft(i)];

  /// Null kalau diisi manual dari kosong.
  final Tx? before;
  Tx tx;
  final List<_ItemDraft> items;

  bool get usesPot => tx.type == TxType.save || tx.type == TxType.withdraw;

  Tx get result {
    final t = usesPot
        ? tx.copyWith(name: tx.pot ?? '', category: () => null, items: [])
        : tx.copyWith(
            name: tx.name.trim(),
            pot: () => null,
            items: tx.type == TxType.expense ? [for (final i in items) i.item] : [],
          );
    return before == null ? t : markCorrections([before!], [t]).single;
  }
}

class _ItemDraft {
  _ItemDraft(this.item);

  Item item;
}

class _EntryScreenState extends State<EntryScreen> {
  Entry? _entry;
  final _createdAt = stamp(DateTime.now());
  List<_Draft> _drafts = [];
  List<Category> _categories = [];
  List<Pot> _pots = [];
  String? _error;
  bool _busy = false;

  Services get _services => widget.services;
  Store get _store => _services.store;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.entryId;
    final entry = id == null ? null : await _store.getEntry(id);
    await _loadChoices();
    if (!mounted) return;
    if (id == null) return setState(() => _drafts = [_Draft(emptyTx(_createdAt))]);
    if (entry == null) return Navigator.of(context).pop();
    final txs = entry.status == EntryStatus.done ? entry.txs : entry.drafts;
    setState(() {
      _entry = entry;
      _drafts = [for (final t in txs) _Draft(t, before: t)];
      if (_drafts.isEmpty) _drafts.add(_Draft(emptyTx(entry.createdAt)));
    });
  }

  Future<void> _loadChoices() async {
    final categories = await _store.listCategories();
    final pots = await _store.listPots();
    if (mounted) {
      setState(() {
        _categories = categories;
        _pots = pots;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on DataError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    final txs = [for (final d in _drafts) d.result];
    for (final t in txs) {
      if (txError(t, _categories, _pots) case final message?) throw DataError(message);
    }
    if (widget.entryId case final id?) {
      await _store.saveEntry(id, txs);
      _close();
    } else {
      final id = await _store.addManual(txs, createdAt: _createdAt);
      _close();
      _services.onResult?.call(id, EntryStatus.done);
    }
  });

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus catetan ini?'),
        content: Text(
          _drafts.length > 1 ? 'Semua ${_drafts.length} catetan dari ketikan ini ikut kehapus.' : 'Ga bisa dibalikin.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Ga jadi')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Hapus')),
        ],
      ),
    );
    if (sure != true) return;
    await _run(() async {
      await _store.deleteEntry(widget.entryId!);
      _close();
    });
  }

  void _close() {
    _services.changed();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (entry?.status) {
          EntryStatus.review => 'Cek dulu',
          EntryStatus.pending => 'Isi manual',
          EntryStatus.done => 'Edit catetan',
          null => widget.entryId == null ? 'Tambah catetan' : '',
        }),
        actions: [
          if (entry != null)
            IconButton(
              tooltip: 'Hapus catetan',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : _delete,
            ),
        ],
      ),
      body: _drafts.isEmpty
          ? const SizedBox()
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (entry != null) ..._intro(entry),
                        for (final (i, d) in _drafts.indexed) ...[
                          if (_drafts.length > 1) _draftHeader(i, d),
                          ..._fields(d),
                          const SizedBox(height: 16),
                        ],
                        TextButton.icon(
                          onPressed: () => setState(() => _drafts.add(_Draft(emptyTx(entry?.createdAt ?? _createdAt)))),
                          icon: const Icon(Icons.add),
                          label: const Text('Catetan lain'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error case final e?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                            ),
                          ),
                        FilledButton(onPressed: _busy ? null : _save, child: const Text('Simpan')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  List<Widget> _intro(Entry entry) => [
    if (entry.rawText.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('Ketikan lo: "${entry.rawText}"', style: Theme.of(context).textTheme.bodyLarge),
      ),
    for (final r in entry.reasons)
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber, size: 20, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 8),
            Expanded(child: Text(reasonText[r]!)),
          ],
        ),
      ),
    if (entry.status == EntryStatus.pending) ...[
      Text(errorText[entry.error] ?? 'Lagi dibaca AI. Ga mau nunggu? Isi di bawah.'),
      Wrap(
        spacing: 8,
        children: [
          if (entry.error == ReadError.key)
            TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pushReplacement(MaterialPageRoute<void>(builder: (_) => SettingsScreen(services: _services))),
              child: const Text('Buka Pengaturan'),
            ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _services.process();
            },
            child: const Text('Coba baca lagi'),
          ),
        ],
      ),
    ],
    const SizedBox(height: 12),
  ];

  Widget _draftHeader(int i, _Draft d) => Row(
    children: [
      Expanded(child: Text('Catetan ${i + 1}', style: Theme.of(context).textTheme.titleMedium)),
      IconButton(
        tooltip: 'Buang catetan ${i + 1}',
        icon: const Icon(Icons.close),
        onPressed: () => setState(() => _drafts.remove(d)),
      ),
    ],
  );

  List<Widget> _fields(_Draft d) {
    final t = d.tx;
    const gap = SizedBox(height: 12);
    return [
      Wrap(
        spacing: 8,
        children: [
          for (final (type, label) in const [
            (TxType.expense, 'Keluar'),
            (TxType.income, 'Masuk'),
            (TxType.save, 'Nabung'),
            (TxType.withdraw, 'Ambil tabungan'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: t.type == type,
              onSelected: (_) => setState(() => d.tx = t.copyWith(type: type)),
            ),
        ],
      ),
      gap,
      _amountField(
        key: (d, 'amount'),
        label: 'Nominal',
        value: t.amount,
        onChanged: (n) => d.tx = d.tx.copyWith(amount: n),
      ),
      gap,
      if (d.usesPot)
        ..._choice(
          key: (d, 'pot'),
          label: 'Pos tabungan',
          value: t.pot,
          names: [for (final p in _pots) p.name],
          onChanged: (v) => d.tx = d.tx.copyWith(pot: () => v),
          create: 'Bikin pos',
          onCreate: (name) => _store.savePot(name: name),
        )
      else ...[
        TextFormField(
          key: ValueKey((d, 'name')),
          initialValue: t.name,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nama'),
          onChanged: (v) => d.tx = d.tx.copyWith(name: v),
        ),
        gap,
        ..._choice(
          key: (d, 'category', t.type),
          label: 'Kategori',
          value: t.category,
          names: _names(t.type),
          onChanged: (v) => d.tx = d.tx.copyWith(category: () => v),
          create: 'Bikin kategori',
          onCreate: (name) => _store.addCategory(name, t.type),
        ),
      ],
      gap,
      _dateField(d),
      gap,
      TextFormField(
        key: ValueKey((d, 'payment')),
        initialValue: t.payment,
        decoration: InputDecoration(
          labelText: t.type == TxType.income || t.type == TxType.withdraw
              ? 'Masuk ke mana (boleh kosong)'
              : 'Keluar dari mana (boleh kosong)',
        ),
        onChanged: (v) => d.tx = d.tx.copyWith(payment: () => v.trim().isEmpty ? null : v.trim()),
      ),
      if (t.type == TxType.expense) ..._itemFields(d),
    ];
  }

  List<String> _names(TxType kind) => [
    for (final c in _categories)
      if (c.kind == kind) c.name,
  ];

  Future<String?> _askName(String title) {
    var name = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title baru'),
        content: TextField(
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nama baru'),
          onChanged: (v) => name = v.trim(),
          onSubmitted: (_) => Navigator.of(context).pop(name),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Ga jadi')),
          TextButton(onPressed: () => Navigator.of(context).pop(name), child: const Text('Bikin')),
        ],
      ),
    );
  }

  /// Pilihan nama, plus tombol bikin baru.
  List<Widget> _choice({
    required Object key,
    required String label,
    required String? value,
    required List<String> names,
    required void Function(String?) onChanged,
    required String create,
    required Future<void> Function(String name) onCreate,
  }) {
    final known = names.contains(value);
    final missing = value != null && value.isNotEmpty && !known;
    return [
      DropdownButtonFormField<String>(
        key: ValueKey((key, known ? value : null, names.length)),
        initialValue: known ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final n in names)
            DropdownMenuItem(
              value: n,
              child: Text(n, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => onChanged(v)),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text('$create ${missing ? value : 'baru'}'),
          onPressed: _busy
              ? null
              : () async {
                  final name = missing ? value : await _askName(create);
                  if (name == null || name.isEmpty) return;
                  await _run(() async {
                    await onCreate(name);
                    await _loadChoices();
                    if (mounted) setState(() => onChanged(name));
                  });
                },
        ),
      ),
    ];
  }

  Widget _amountField({
    required Object key,
    required String label,
    required int value,
    required void Function(int) onChanged,
    bool allowNegative = false,
  }) => TextFormField(
    key: ValueKey(key),
    initialValue: value == 0 ? '' : formatRupiah(value),
    keyboardType: TextInputType.numberWithOptions(signed: allowNegative),
    inputFormatters: [_RupiahFormatter(allowNegative: allowNegative)],
    decoration: InputDecoration(labelText: label, prefixText: 'Rp '),
    onChanged: (v) => setState(() => onChanged(int.tryParse(v.replaceAll('.', '')) ?? 0)),
  );

  Widget _dateField(_Draft d) {
    final valid = isRealDate(d.tx.date);
    return InkWell(
      onTap: () async {
        final current = valid ? DateTime.parse(d.tx.date) : DateTime.now();
        final first = DateTime(2000), last = DateTime(2100);
        final picked = await showDatePicker(
          context: context,
          initialDate: current.isBefore(first) || current.isAfter(last) ? DateTime.now() : current,
          firstDate: first,
          lastDate: last,
        );
        if (picked != null && mounted) {
          setState(() => d.tx = d.tx.copyWith(date: stamp(picked).substring(0, 10)));
        }
      },
      child: InputDecorator(
        decoration: const InputDecoration(labelText: 'Tanggal', suffixIcon: Icon(Icons.calendar_today)),
        child: Text(
          valid
              ? '${dayLabel(d.tx.date, stamp(DateTime.now()).substring(0, 10))} ${d.tx.date.substring(0, 4)}'
              : 'Pilih tanggal',
        ),
      ),
    );
  }

  List<Widget> _itemFields(_Draft d) {
    final diff = difference(d.tx.copyWith(items: [for (final i in d.items) i.item]));
    return [
      for (final i in d.items) ...[
        const Divider(height: 32),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey((i, 'name')),
                initialValue: i.item.name,
                decoration: const InputDecoration(labelText: 'Nama barang'),
                onChanged: (v) => i.item = i.item.copyWith(name: v),
              ),
            ),
            IconButton(
              tooltip: 'Buang barang',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => d.items.remove(i)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _amountField(
          key: (i, 'price'),
          label: 'Harga',
          value: i.item.price,
          allowNegative: true,
          onChanged: (n) => i.item = i.item.copyWith(price: n),
        ),
        const SizedBox(height: 12),
        ..._choice(
          key: (i, 'category'),
          label: 'Kategori barang',
          value: i.item.category,
          names: _names(TxType.expense),
          onChanged: (v) => i.item = i.item.copyWith(category: v),
          create: 'Bikin kategori',
          onCreate: (name) => _store.addCategory(name, TxType.expense),
        ),
      ],
      if (d.items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(
            children: [
              const Expanded(child: Text('Selisih (diskon/pajak)')),
              Text(formatRupiah(diff), style: TextStyle(color: diff == 0 ? null : Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () =>
              setState(() => d.items.add(_ItemDraft(Item(name: '', price: 0, category: d.tx.category ?? '')))),
          icon: const Icon(Icons.add),
          label: const Text('Barang'),
        ),
      ),
    ];
  }
}

/// Menulis titik ribuan sambil user mengetik.
class _RupiahFormatter extends TextInputFormatter {
  _RupiahFormatter({required this.allowNegative});

  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final minus = allowNegative && newValue.text.startsWith('-') ? '-' : '';
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 12) return oldValue;
    final text = minus + (digits.isEmpty ? '' : formatRupiah(int.parse(digits)));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
