import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/dates.dart';

void main() {
  test('stempel waktu lokal tanpa milidetik', () {
    expect(stamp(DateTime(2026, 1, 5, 7, 3, 9, 123)), '2026-01-05T07:03:09');
  });

  test('pindah bulan melewati tahun', () {
    expect(shiftMonth('2026-12', 1), '2027-01');
    expect(shiftMonth('2026-01', -1), '2025-12');
  });

  test('label', () {
    expect(monthLabel('2026-12'), 'Desember 2026');
    expect(dayLabel('2026-12-31', '2026-12-31'), 'Hari ini');
    expect(dayLabel('2026-12-31', '2027-01-01'), 'Kemarin');
    expect(dayLabel('2026-12-29', '2026-12-31'), 'Selasa, 29 Desember');
  });
}
