const _months = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];
const _days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

/// Waktu lokal seperti yang disimpan di `created_at`.
String stamp(DateTime t) => t.toIso8601String().substring(0, 19);

/// [month] berbentuk `2026-12`.
String shiftMonth(String month, int by) {
  final d = DateTime.parse('$month-01');
  return DateTime(d.year, d.month + by).toIso8601String().substring(0, 7);
}

String monthLabel(String month) {
  final d = DateTime.parse('$month-01');
  return '${_months[d.month - 1]} ${d.year}';
}

String dayLabel(String date, String today) {
  final d = DateTime.parse(date);
  // Lewat UTC supaya pergantian jam tidak menggeser selisih hari.
  final diff = DateTime.parse('${today}T00:00:00Z').difference(DateTime.parse('${date}T00:00:00Z')).inDays;
  return switch (diff) {
    0 => 'Hari ini',
    1 => 'Kemarin',
    _ => '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}',
  };
}
