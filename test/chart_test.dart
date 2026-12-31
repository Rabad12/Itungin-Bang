import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/chart.dart';

void main() {
  ({int id, String name, int total}) t(int id, int total) => (id: id, name: 'k$id', total: total);

  test('urut, persen, dan panjang batang', () {
    final rows = chartRows([t(1, 900000), t(2, 1200000), t(3, 900000)], []);
    expect(rows.first.id, 2);
    expect(rows.first.percent, 40);
    expect(rows.first.barFraction, 1);
    expect(rows[1].barFraction, 0.75);
  });

  test('perubahan dari bulan lalu', () {
    ChartRow row(int now, List<({int id, String name, int total})> prev) => chartRows([t(1, now)], prev).single;
    expect((row(1200000, [t(1, 890000)]).change, row(1200000, [t(1, 890000)]).changePercent), (Change.up, 35));
    expect((row(500, [t(1, 1000)]).change, row(500, [t(1, 1000)]).changePercent), (Change.down, 50));
    expect(row(500, []).change, Change.isNew);
    expect(row(500, [t(1, 0)]).change, Change.isNew);
    expect(row(500, [t(1, 500)]).change, Change.same);
  });

  test('total minus atau nol tidak merusak grafik', () {
    final rows = chartRows([t(1, 1000), t(2, -200)], []);
    expect(rows.last.barFraction, 0);
    expect(chartRows([t(1, 0)], []).single.percent, 0);
    expect(chartRows([t(1, 0)], []).single.barFraction, 0);
    expect(chartRows([], []), isEmpty);
  });
}
