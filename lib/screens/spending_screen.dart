import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/amount.dart';
import '../logic/dates.dart';
import '../logic/db.dart';
import 'entry_screen.dart';

/// Daftar catatan di balik satu batang grafik.
class SpendingScreen extends StatefulWidget {
  const SpendingScreen({super.key, required this.services, required this.title, required this.load});

  final Services services;
  final String title;
  final Future<List<Spending>> Function() load;

  @override
  State<SpendingScreen> createState() => _SpendingScreenState();
}

class _SpendingScreenState extends State<SpendingScreen> {
  List<Spending>? _rows;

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
    final rows = await widget.load();
    if (mounted) setState(() => _rows = rows);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final today = stamp(DateTime.now()).substring(0, 10);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: rows == null
          ? const SizedBox()
          : SafeArea(
              child: ListView(
                children: [
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('Udah ga ada catetan di sini.', textAlign: TextAlign.center),
                    ),
                  for (final r in rows)
                    ListTile(
                      title: Text(r.name),
                      subtitle: Text(dayLabel(r.date, today)),
                      trailing: Text(
                        formatRupiah(r.amount),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EntryScreen(services: widget.services, entryId: r.entryId),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
