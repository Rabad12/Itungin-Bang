import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/amount.dart';
import '../logic/db.dart';
import '../logic/models.dart';
import 'entry_screen.dart';
import 'rupiah_field.dart';

/// Sisa uang per sumber.
class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key, required this.services});

  final Services services;

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  List<Source>? _sources;

  @override
  void initState() {
    super.initState();
    widget.services.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.services.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final sources = await widget.services.store.listSources();
    if (mounted) setState(() => _sources = sources);
  }

  void _edit([Source? source]) => showDialog<void>(
    context: context,
    builder: (_) => _SourceDialog(services: widget.services, source: source),
  );

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Uang')),
      body: sources == null
          ? const SizedBox()
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total sisa', style: text.bodyLarge),
                      Text(formatRupiah(sources.fold(0, (sum, s) => sum + s.balance)), style: text.headlineLarge),
                    ],
                  ),
                ),
                const Divider(),
                if (sources.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Belum ada sumber uang.\nTambahin gopay, bank, atau tunai lo.',
                      textAlign: TextAlign.center,
                      style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                for (final s in sources)
                  ListTile(
                    title: Text(s.name),
                    trailing: Text(
                      formatRupiah(s.balance),
                      style: text.titleMedium?.copyWith(
                        color: s.balance < 0 ? scheme.error : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () => _edit(s),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _edit,
                        icon: const Icon(Icons.add),
                        label: const Text('Tambah sumber'),
                      ),
                      if (sources.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => EntryScreen(services: widget.services, type: TxType.move),
                            ),
                          ),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Pindah uang'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _SourceDialog extends StatefulWidget {
  const _SourceDialog({required this.services, this.source});

  final Services services;

  /// Null untuk sumber baru.
  final Source? source;

  @override
  State<_SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<_SourceDialog> {
  late String _name = widget.source?.name ?? '';
  late int _balance = widget.source?.balance ?? 0;
  String? _error;
  bool _busy = false;

  Future<void> _run(Future<void> Function(Store store) action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action(widget.services.store);
      widget.services.changed();
      if (mounted) Navigator.of(context).pop();
    } on DataError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      _busy = false;
    }
  }

  Future<void> _delete(Source source) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hapus ${source.name}?'),
        content: const Text('Ilang dari daftar dan total sisa. Catetannya tetep ada.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Ga jadi')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Hapus')),
        ],
      ),
    );
    if (sure == true) await _run((store) => store.deleteSource(source.id));
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    return AlertDialog(
      scrollable: true,
      title: Text(source == null ? 'Sumber uang baru' : 'Ubah sumber uang'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          TextFormField(
            initialValue: _name,
            autofocus: source == null,
            decoration: InputDecoration(labelText: 'Nama', errorText: _error, errorMaxLines: 3),
            onChanged: (v) => _name = v,
          ),
          const SizedBox(height: 16),
          RupiahField(label: 'Isi sekarang', value: _balance, allowNegative: true, onChanged: (n) => _balance = n),
        ],
      ),
      actions: [
        if (source != null) TextButton(onPressed: () => _delete(source), child: const Text('Hapus')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Ga jadi')),
        FilledButton(
          onPressed: () => _run((store) => store.saveSource(id: source?.id, name: _name, balance: _balance)),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
