enum Change { up, down, same, isNew }

class ChartRow {
  const ChartRow({
    required this.id,
    required this.name,
    required this.total,
    required this.percent,
    required this.barFraction,
    required this.change,
    required this.changePercent,
  });

  final Object id;
  final String name;
  final int total;

  /// Bagian dari semua pengeluaran bulan itu.
  final int percent;

  /// Panjang batang dibanding kategori terbesar, 0 sampai 1.
  final double barFraction;

  /// Dibanding bulan sebelumnya.
  final Change change;
  final int changePercent;
}

List<ChartRow> chartRows(
  List<({Object id, String name, int total})> now,
  List<({Object id, String name, int total})> prev,
) {
  final sorted = [...now]..sort((a, b) => b.total - a.total);
  final sum = sorted.fold(0, (s, r) => s + r.total);
  final largest = sorted.isEmpty ? 0 : sorted.first.total;
  final before = {for (final p in prev) p.id: p.total};
  return [
    for (final r in sorted)
      () {
        final old = before[r.id] ?? 0;
        return ChartRow(
          id: r.id,
          name: r.name,
          total: r.total,
          percent: sum > 0 ? (r.total * 100 / sum).round() : 0,
          barFraction: largest > 0 && r.total > 0 ? r.total / largest : 0,
          change: old <= 0
              ? Change.isNew
              : r.total > old
              ? Change.up
              : r.total < old
              ? Change.down
              : Change.same,
          changePercent: old <= 0 ? 0 : ((r.total - old).abs() * 100 / old).round(),
        );
      }(),
  ];
}
