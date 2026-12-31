import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/amount.dart';
import '../logic/chart.dart';
import '../logic/dates.dart';
import '../logic/db.dart';
import '../logic/models.dart';
import 'month_title.dart';
import 'spending_screen.dart';

typedef _Trend = List<({String month, int income, int expense})>;

class ChartsScreen extends StatefulWidget {
  const ChartsScreen({super.key, required this.services});

  final Services services;

  @override
  State<ChartsScreen> createState() => _ChartsScreenState();
}

class _ChartsScreenState extends State<ChartsScreen> {
  List<ChartRow>? _categories;
  List<ChartRow> _paidFrom = [];
  List<ChartRow> _receivedTo = [];
  _Trend _trend = [];

  Store get _store => widget.services.store;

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
    final month = widget.services.month;
    final last = shiftMonth(month, -1);
    final categories = chartRows(await _store.categoryTotals(month), await _store.categoryTotals(last));
    final paidFrom = chartRows(await _store.paymentTotals(month), await _store.paymentTotals(last));
    final receivedTo = chartRows(
      await _store.paymentTotals(month, type: TxType.income),
      await _store.paymentTotals(last, type: TxType.income),
    );
    final trend = await _store.monthlyTrend(month, 6);
    if (!mounted || month != widget.services.month) return;
    setState(() {
      _categories = categories;
      _paidFrom = paidFrom;
      _receivedTo = receivedTo;
      _trend = trend;
    });
  }

  void _open(String title, Future<List<Spending>> Function() load) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SpendingScreen(services: widget.services, title: title, load: load),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    final month = widget.services.month;
    // Kalau bulan lalu kosong, "bulan lalu ga ada" di semua baris tidak memberi tahu apa-apa.
    final last = _trend.length > 1 ? _trend[_trend.length - 2] : null;
    final compareExpense = (last?.expense ?? 0) > 0;
    final compareIncome = (last?.income ?? 0) > 0;
    return Scaffold(
      appBar: AppBar(title: MonthTitle(services: widget.services), titleSpacing: 4),
      body: categories == null
          ? const SizedBox()
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (categories.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Belum ada pengeluaran di bulan ini.', textAlign: TextAlign.center),
                  )
                else ...[
                  const _Heading('Per kategori'),
                  for (final r in categories)
                    _Bar(
                      row: r,
                      compare: compareExpense,
                      onTap: () => _open(r.name, () => _store.categorySpending(month, r.id as int)),
                    ),
                  const _Heading('Keluar dari mana'),
                  for (final r in _paidFrom)
                    _Bar(
                      row: r,
                      compare: compareExpense,
                      onTap: () => _open('Keluar dari ${r.name}', () => _store.paymentSpending(month, r.id as String)),
                    ),
                ],
                if (_receivedTo.isNotEmpty) ...[
                  const _Heading('Masuk ke mana'),
                  for (final r in _receivedTo)
                    _Bar(
                      row: r,
                      compare: compareIncome,
                      onTap: () => _open(
                        'Masuk ke ${r.name}',
                        () => _store.paymentSpending(month, r.id as String, type: TxType.income),
                      ),
                    ),
                ],
                if (_trend.any((t) => t.income > 0 || t.expense > 0)) ...[
                  const _Heading('Masuk vs keluar'),
                  _TrendChart(_trend),
                ],
              ],
            ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.row, required this.compare, required this.onTap});

  final ChartRow row;
  final bool compare;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(row.name, style: text.bodyLarge)),
                Text(formatRupiah(row.total), style: text.titleMedium?.copyWith(fontFeatures: _tabular)),
              ],
            ),
            const SizedBox(height: 6),
            FractionallySizedBox(
              widthFactor: row.barFraction,
              child: Container(
                height: 12,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text('${row.percent}%', style: muted),
                if (compare)
                  Expanded(
                    child: Text(switch (row.change) {
                      Change.up => ' · naik ${row.changePercent}% dari bulan lalu',
                      Change.down => ' · turun ${row.changePercent}% dari bulan lalu',
                      Change.same => ' · sama kayak bulan lalu',
                      Change.isNew => ' · bulan lalu ga ada',
                    }, style: muted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Kolom berpasangan per bulan. Tabel di bawahnya memuat angka pastinya.
class _TrendChart extends StatelessWidget {
  const _TrendChart(this.trend);

  final _Trend trend;

  static const _height = 140.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    // Pasangan warna yang tetap terbedakan untuk buta warna, di latar terang dan gelap.
    final (income, expense) = theme.brightness == Brightness.dark
        ? (const Color(0xFF3987E5), const Color(0xFFD95926))
        : (const Color(0xFF2A78D6), const Color(0xFFEB6834));
    final largest = trend.fold(0, (m, t) => [m, t.income, t.expense].reduce((a, b) => a > b ? a : b));

    Widget column(int value, Color color) => Container(
      width: 14,
      height: _height * value / largest,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
    Widget legend(String label, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(label, style: text.bodyMedium),
      ],
    );
    TableRow row(List<String> cells, TextStyle? style) => TableRow(
      children: [
        for (final (i, c) in cells.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(c, style: style, textAlign: i == 0 ? TextAlign.start : TextAlign.end),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 16, children: [legend('Masuk', income), legend('Keluar', expense)]),
          const SizedBox(height: 16),
          // Pembaca layar memakai tabelnya.
          ExcludeSemantics(
            child: Column(
              children: [
                Container(
                  height: _height + 1,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final t in trend)
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [column(t.income, income), const SizedBox(width: 2), column(t.expense, expense)],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final t in trend)
                      Expanded(
                        child: Text(_short(t.month), textAlign: TextAlign.center, maxLines: 1, style: text.bodySmall),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Table(
            children: [
              row(['Bulan', 'Masuk', 'Keluar'], text.labelLarge),
              for (final t in trend.reversed)
                row([
                  _short(t.month),
                  formatRupiah(t.income),
                  formatRupiah(t.expense),
                ], text.bodyMedium?.copyWith(fontFeatures: _tabular)),
            ],
          ),
        ],
      ),
    );
  }
}

String _short(String month) => monthLabel(month).substring(0, 3);

const _tabular = [FontFeature.tabularFigures()];
