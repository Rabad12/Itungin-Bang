import 'gemini.dart';
import 'models.dart';
import 'parse.dart';

Tx emptyTx(String createdAt) => Tx(type: TxType.expense, name: '', amount: 0, date: createdAt.substring(0, 10));

/// Pesan kesalahan pertama, atau null kalau boleh disimpan.
String? txError(Tx t, List<Category> categories, List<Pot> pots) {
  bool known(String? name, TxType kind) => categories.any((c) => c.kind == kind && c.name == name);

  if (t.amount <= 0) return 'Isi nominalnya dulu.';
  if (!isRealDate(t.date)) return 'Tanggalnya belum benar.';
  if (t.type.usesPot) {
    return pots.any((p) => p.name == t.pot) ? null : 'Pilih pos tabungannya dulu.';
  }
  if (t.type == TxType.move) {
    final from = cleanPayment(t.payment), to = cleanPayment(t.moveTo);
    if (from == null || to == null) return 'Pilih uangnya dari mana dan ke mana.';
    return from.toLowerCase() == to.toLowerCase() ? 'Asal dan tujuannya ga boleh sama.' : null;
  }
  if (t.name.trim().isEmpty) return 'Isi namanya dulu.';
  if (!known(t.category, t.type)) return 'Pilih kategorinya dulu.';
  for (final i in t.items) {
    if (i.name.trim().isEmpty) return 'Ada barang yang belum punya nama.';
    if (!known(i.category, TxType.expense)) return 'Pilih kategori untuk ${i.name}.';
  }
  return null;
}

/// Menandai kategori yang diganti user, supaya diingat untuk nama yang sama.
List<Tx> markCorrections(List<Tx> before, List<Tx> after) => [
  for (final (i, t) in after.indexed)
    i < before.length
        ? t.copyWith(categoryCorrected: before[i].categoryCorrected || before[i].category != t.category)
        : t,
];

/// Total struk dikurangi jumlah barangnya.
int difference(Tx t) => t.items.isEmpty ? 0 : t.amount - t.items.fold(0, (sum, i) => sum + i.price);

const reasonText = {
  ReviewReason.unsure: 'AI kurang yakin sama hasilnya.',
  ReviewReason.noTransaction: 'Ga ketemu transaksi di sini. Isi manual atau hapus.',
  ReviewReason.unreadable: 'Ga kebaca. Isi manual atau hapus.',
  ReviewReason.amountMismatch: 'Nominalnya beda dari yang lo ketik.',
  ReviewReason.amountSmall: 'Nominalnya di bawah Rp1.000.',
  ReviewReason.dateOdd: 'Tanggalnya aneh.',
  ReviewReason.newCategory: 'Kategorinya belum ada.',
  ReviewReason.unknownPot: 'Pos tabungannya belum ada.',
  ReviewReason.potShort: 'Yang diambil lebih gede dari isi posnya.',
  ReviewReason.photo: 'Hasil foto, cocokin dulu sama struknya.',
  ReviewReason.sumMismatch: 'Jumlah barang ga sama dengan totalnya. Bisa diskon atau pajak, bisa juga salah baca.',
  ReviewReason.moveUnclear: 'Cek lagi uangnya pindah dari mana ke mana.',
};

const errorText = {
  ReadError.offline: 'Nunggu internet',
  ReadError.quota: 'Jatah Gemini abis, dicoba lagi nanti',
  ReadError.key: 'Kunci Gemini belum bener',
  ReadError.server: 'Gemini lagi error, dicoba lagi nanti',
};
