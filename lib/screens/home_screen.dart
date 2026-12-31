import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/amount.dart';
import '../logic/dates.dart';
import '../logic/db.dart';
import '../logic/form.dart';
import '../logic/models.dart';
import 'entry_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final Services services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _input = TextEditingController();
  late String _month = _today.substring(0, 7);
  bool _saving = false;
  List<Entry>? _entries;
  bool _hasKey = true;
  ({int income, int expense, int saved}) _summary = (income: 0, expense: 0, saved: 0);

  Services get _services => widget.services;
  String get _today => stamp(DateTime.now()).substring(0, 10);

  @override
  void initState() {
    super.initState();
    _services.addListener(_load);
    _services.onResult = _showResult;
    _load();
  }

  @override
  void dispose() {
    _services.removeListener(_load);
    _services.onResult = null;
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final month = _month;
    final entries = await _services.store.listEntries(month);
    final summary = await _services.store.monthSummary(month);
    final key = await _services.loadKey();
    if (!mounted || month != _month) return;
    setState(() {
      _entries = entries;
      _summary = summary;
      _hasKey = key != null;
    });
  }

  void _goTo(String month) {
    _month = month;
    _load();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await _services.store.addEntry(rawText: text, createdAt: stamp(DateTime.now()));
      _input.clear();
      _goTo(_today.substring(0, 7));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    await _services.process();
  }

  Future<void> _showResult(int id, EntryStatus outcome) async {
    if (outcome != EntryStatus.done) return;
    final entry = await _services.store.getEntry(id);
    if (entry == null || !mounted) return;
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(savedText(entry.txs)),
          duration: const Duration(seconds: 6),
          persist: false,
          action: SnackBarAction(
            label: 'Batal',
            onPressed: () async {
              await _services.store.deleteEntry(id);
              _services.changed();
            },
          ),
        ),
      );
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          IconButton(
            tooltip: 'Bulan sebelumnya',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _goTo(shiftMonth(_month, -1)),
          ),
          Flexible(child: Text(monthLabel(_month), style: Theme.of(context).textTheme.titleMedium)),
          IconButton(
            tooltip: 'Bulan berikutnya',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _goTo(shiftMonth(_month, 1)),
          ),
        ],
      ),
      titleSpacing: 4,
      actions: [
        IconButton(
          tooltip: 'Pengaturan',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _open(SettingsScreen(services: _services)),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          // Scaffold sendiri supaya pesan muncul di atas kolom ketik, bukan menutupinya.
          Expanded(
            child: ScaffoldMessenger(
              key: _messenger,
              child: Scaffold(
                body: _list(context),
                floatingActionButton: FloatingActionButton(
                  tooltip: 'Isi sendiri',
                  onPressed: () => _open(EntryScreen(services: _services)),
                  child: const Icon(Icons.add),
                ),
              ),
            ),
          ),
          _composer(),
        ],
      ),
    ),
  );

  Widget _composer() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    child: ValueListenableBuilder(
      valueListenable: _input,
      builder: (_, value, _) => TextField(
        controller: _input,
        minLines: 1,
        maxLines: 4,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.send,
        // Bawaannya menutup keyboard, padahal sering mencatat beberapa sekaligus.
        onEditingComplete: () {},
        onSubmitted: (_) => _send(),
        decoration: InputDecoration(
          hintText: 'indomaret 80K gopay',
          suffixIcon: IconButton(
            tooltip: 'Catat',
            icon: const Icon(Icons.send),
            onPressed: value.text.trim().isEmpty || _saving ? null : _send,
          ),
        ),
      ),
    ),
  );

  Widget _list(BuildContext context) {
    final entries = _entries;
    if (entries == null) return const SizedBox();
    final rows = [
      for (final e in entries)
        if (e.status == EntryStatus.done) ...[
          for (final t in e.txs)
            if (t.date.startsWith(_month)) (date: t.date, entry: e, tx: t as Tx?),
        ] else
          (date: e.createdAt.substring(0, 10), entry: e, tx: null),
    ];
    final days = {for (final r in rows) r.date}.toList()..sort((a, b) => b.compareTo(a));
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      // Ruang supaya baris terakhir tidak tertutup tombol +.
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            children: [
              for (final (label, amount) in [
                ('Masuk', _summary.income),
                ('Keluar', _summary.expense),
                ('Ditabung', _summary.saved),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text(label, style: text.bodyLarge)),
                      Text(formatRupiah(amount), style: text.titleMedium?.copyWith(fontFeatures: _tabular)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const Divider(),
        if (!_hasKey)
          Card.filled(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AI belum nyala. Pasang kunci Gemini dulu.', style: text.bodyLarge),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _open(SettingsScreen(services: _services)),
                    child: const Text('Pasang kunci'),
                  ),
                ],
              ),
            ),
          ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Belum ada catetan di bulan ini.\nCoba ketik: indomaret 80K gopay',
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        for (final day in days) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Semantics(
              header: true,
              child: Text(dayLabel(day, _today), style: text.titleSmall?.copyWith(color: scheme.primary)),
            ),
          ),
          for (final r in rows)
            if (r.date == day) r.tx == null ? _waiting(r.entry, scheme) : _saved(r.entry, r.tx!, scheme, text),
        ],
      ],
    );
  }

  void _openEntry(Entry e) => _open(EntryScreen(services: _services, entryId: e.id));

  Widget _saved(Entry e, Tx t, ColorScheme scheme, TextTheme text) {
    final (amount, note) = switch (t.type) {
      TxType.expense => ('-${formatRupiah(t.amount)}', t.category),
      TxType.income => ('+${formatRupiah(t.amount)}', t.category),
      TxType.save => (formatRupiah(t.amount), 'Ditabung'),
      TxType.withdraw => (formatRupiah(t.amount), 'Diambil dari tabungan'),
    };
    return ListTile(
      title: Text(t.name),
      subtitle: Text([?note, ?t.payment].join(' · ')),
      trailing: Text(
        amount,
        style: text.titleMedium?.copyWith(
          color: t.type == TxType.income ? scheme.primary : null,
          fontFeatures: _tabular,
        ),
      ),
      onTap: () => _openEntry(e),
    );
  }

  Widget _waiting(Entry e, ColorScheme scheme) {
    final review = e.status == EntryStatus.review;
    return ListTile(
      leading: Icon(
        review ? Icons.warning_amber : Icons.hourglass_empty,
        color: review ? scheme.error : scheme.onSurfaceVariant,
      ),
      title: Text(e.rawText.isEmpty ? 'Foto struk' : '"${e.rawText}"'),
      subtitle: Text(review ? 'Cek dulu' : errorText[e.error] ?? 'Lagi dibaca AI'),
      onTap: () => _openEntry(e),
    );
  }
}

const _tabular = [FontFeature.tabularFigures()];

String savedText(List<Tx> txs) {
  if (txs.length > 1) return 'Kesimpen ${txs.length} catetan: ${txs.map((t) => t.name).join(', ')}';
  final t = txs.single;
  final note = switch (t.type) {
    TxType.save => 'Ditabung',
    TxType.withdraw => 'Diambil dari tabungan',
    _ => t.category,
  };
  return 'Kesimpen: ${t.name} ${formatRupiah(t.amount)} · $note';
}
