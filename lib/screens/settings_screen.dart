import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/gemini.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services});

  final Services services;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _keyPage = 'https://aistudio.google.com/apikey';

  final _input = TextEditingController();
  bool _hasKey = false;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    widget.services.loadKey().then((k) {
      if (mounted) setState(() => _hasKey = k != null);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _input.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final error = await testKey(widget.services.read, key);
    if (error != ReadError.key) {
      await widget.services.saveKey(key);
      widget.services.changed();
      widget.services.process();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != ReadError.key) {
        _hasKey = true;
        _input.clear();
      }
      _message = switch (error) {
        null => 'Kuncinya bener dan udah kesimpen.',
        ReadError.key => 'Kuncinya ditolak Google. Coba salin ulang.',
        ReadError.quota => 'Kuncinya kesimpen, tapi jatahnya lagi abis.',
        _ => 'Kuncinya kesimpen, tapi belum bisa dites. Cek internet lo.',
      };
    });
  }

  Future<void> _remove() async {
    await widget.services.saveKey(null);
    widget.services.changed();
    if (mounted) {
      setState(() {
        _hasKey = false;
        _message = 'Kuncinya udah dihapus dari HP ini.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Kunci Gemini', style: text.titleLarge),
            const SizedBox(height: 8),
            const Text('Dipake AI buat baca ketikan lo. Kuncinya cuma disimpen di HP ini. Bikin gratis di:'),
            Row(
              children: [
                const Expanded(child: SelectableText(_keyPage)),
                IconButton(
                  tooltip: 'Salin link',
                  icon: const Icon(Icons.copy),
                  onPressed: () => Clipboard.setData(const ClipboardData(text: _keyPage)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _input,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: _hasKey ? 'Ganti kunci' : 'Tempel kunci di sini',
                helperText: _hasKey ? 'Kunci udah ada.' : null,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Lagi dites…' : 'Tes dan simpan')),
            if (_hasKey) TextButton(onPressed: _busy ? null : _remove, child: const Text('Hapus kunci')),
            if (_message case final m?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(liveRegion: true, child: Text(m)),
              ),
            const SizedBox(height: 16),
            const Text(
              'Di jatah gratis, ketikan dan foto lo bisa dipake Google buat ngembangin produknya. '
              'Tutupin nama atau nomor kartu di struk.',
            ),
          ],
        ),
      ),
    );
  }
}
