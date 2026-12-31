import 'package:flutter_test/flutter_test.dart';
import 'package:itungin_bang/logic/amount.dart';

void main() {
  const cases = {
    'indomaret 80K gopay': [80000],
    'bensin 50rb': [50000],
    'makan 25 ribu': [25000],
    'gaji 5jt bca': [5000000],
    'laptop 1,5jt': [1500000],
    'laptop 1.5 juta': [1500000],
    'rita 80.000': [80000],
    'Rp1.250.000 kos': [1250000],
    '1.500rb kos': [1500000],
    'kopi 25k ovo, parkir 5k cash': [25000, 5000],
    '2 kopi 25k': [2, 25000],
    'indomaret 80': [80],
    'makan cepek': <int>[],
    'makan anak2': <int>[],
    'beras 5kg 70k': [5, 70000],
  };
  cases.forEach((text, want) {
    test(text, () => expect(extractAmounts(text), want));
  });

  test('formatRupiah', () {
    expect(formatRupiah(1250000), '1.250.000');
    expect(formatRupiah(80000), '80.000');
    expect(formatRupiah(500), '500');
    expect(formatRupiah(-80000), '-80.000');
  });
}
