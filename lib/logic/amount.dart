final _number = RegExp(
  r'(?:(?<![\p{L}\d.,])|(?<=(?<!\p{L})rp\.?\s?))(\d+(?:[.,]\d+)*)(?:\s*(k|rb|ribu|jt|juta)(?!\p{L}))?',
  caseSensitive: false,
  unicode: true,
);

const _units = {'k': 1000, 'rb': 1000, 'ribu': 1000, 'jt': 1000000, 'juta': 1000000};

/// Semua angka yang tertulis di ketikan, dalam rupiah penuh.
///
/// Kata seperti "cepek" sengaja tidak dibaca, supaya catatannya dicek user.
List<int> extractAmounts(String text) => [for (final m in _number.allMatches(text)) ?_value(m[1]!, m[2])];

int? _value(String digits, String? unit) {
  final scale = _units[unit?.toLowerCase()] ?? 1;
  final groups = digits.split(RegExp('[.,]'));
  if (groups.skip(1).every((g) => g.length == 3)) {
    final n = int.tryParse(groups.join());
    return n == null ? null : n * scale;
  }
  if (groups.length != 2 || scale == 1) return null;
  final [whole, fraction] = groups;
  final n = double.tryParse('$whole.$fraction');
  return n == null ? null : (n * scale).round();
}

String formatRupiah(int n) => n.toString().replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => '.');
