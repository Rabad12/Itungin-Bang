# Sumber uang

Status: disetujui 2026-12-31. Pelengkap `2026-12-30-itungin-bang-design.md`, dan menggantikan bagian "saldo per rekening/e-wallet ga masuk versi 1" di sana.

## Tujuan

Pengguna pengen liat sisa duitnya berapa, per sumber (gopay, jago, BCA, tunai) dan totalnya.

## Cara yang dipertimbangkan

| Cara | Untung rugi |
|---|---|
| 1. Jalan sendiri, bisa disamain | Catetan otomatis ngubah isi sumber. Top up berarti benerin dua angka sendiri |
| **2. Nomor 1 ditambah "Pindah uang" (dipilih)** | Lebih jarang meleset, tapi tiap top up harus dicatet |
| 3. Angka diisi manual terus | Paling gampang dibikin, tapi "sisa" basi tiap abis jajan |

Nomor 2 dipilih pengguna: sumber uang nyambung sama catetan, dan uang bisa dipindah, misal transfer ke gopay dari jago.

## Yang diminta pengguna

- Sumber bisa ditambah sendiri, isinya diketik sendiri.
- "Keluar dari mana" di form jadi dropdown dari daftar sumber.
- `kopi 20k ovo` padahal ovo belum ada: ovo langsung ditambahin mulai dari 0, jadi isinya -20.000. Ga perlu "cek dulu".
- Uang bisa dipindah antar sumber, misal transfer ke gopay dari jago.

## Cara kerjanya

**Tab "Uang"**, di antara Catet dan Grafik:

- Total sisa di atas, lalu daftar sumber dengan isinya. Yang minus ditulis pake tanda minus.
- **+ Tambah sumber**: nama dan isi sekarang (kosong = 0).
- Ketuk sumber: ganti nama, ganti isi, atau hapus.

**Isi sumber** = isi awal + masuk + ambil tabungan + pindahan masuk - keluar - nabung - pindahan keluar, dari semua catetan yang udah kesimpen. Catetan yang masih dibaca AI atau "cek dulu" belum dihitung.

- Waktu pengguna ngetik isi baru, isi awalnya yang disesuaikan supaya hasilnya pas sama yang diketik. Catetan sesudahnya jalan dari situ.
- Catetan diedit, dihapus, atau di-Batal: isinya ikut berubah.
- Catetan tanpa sumber ga ngubah isi sumber mana pun.

**Form**: "Keluar dari mana" dan "Masuk ke mana" jadi dropdown berisi semua sumber, "Ga disebut", dan "Tambah sumber".

**Pindah uang** itu jenis catetan kelima, di sebelah Keluar, Masuk, Nabung, dan Ambil tabungan:

- Isinya nominal, Dari, Ke, dan tanggal. Dari dan Ke wajib diisi dan ga boleh sama.
- Sumber asal berkurang, sumber tujuan nambah, total sisa tetep.
- Bukan pengeluaran dan bukan pemasukan, jadi ga masuk ringkasan bulan dan grafik.
- Bisa lewat tombol +, lewat tombol "Pindah uang" di tab Uang, atau diketik: `tf ke gopay dari jago 100rb`.
- Di daftar catetan tampil `jago → gopay` tanpa tanda plus atau minus.

**AI**: nama sumber dikirim ke Gemini supaya ejaannya cocok. Isinya ga pernah dikirim.

## Keputusan gw, bisa dikoreksi

- Sumber dari catetan lama otomatis masuk daftar pas aplikasi di-update, dengan aturan yang sama kayak ovo (mulai dari 0). Pengguna tinggal ngetik isi yang bener.
- Transfer ke orang (`tf ke mama 100rb dari jago`) itu pengeluaran, bukan pindah uang.
- Pindah uang yang salah satu ujungnya ga disebut, atau tujuannya belum ada di daftar sumber, masuk "cek dulu". Kalo salah tebak, pengeluaran asli bisa ga kehitung atau nama orang jadi sumber.
- Biaya admin yang disebut jadi catetan pengeluaran sendiri dari sumber asal.
- Nabung ngurangin isi sumbernya, karena uangnya udah disisihin.
- Hapus sumber: hilang dari daftar dan total, catetannya tetep ada. Kalo namanya dipake lagi, sumbernya muncul lagi.
- Ganti nama sumber: catetan lamanya ikut ganti nama. Nama yang udah dipake sumber lain ditolak.
- `dompet` dan `cash` tetep jadi Tunai. Huruf besar kecil dianggap sama.
- Batal ga ngehapus sumber yang baru kebikin. Isinya balik jadi 0 dan bisa dihapus sendiri.
- Isi sumber ikut ke backup.

## Ga dibikin sekarang

Riwayat isi sumber, dan nyambung langsung ke bank atau e-wallet.

## Batasan

- Data di HP pengguna ga boleh hilang waktu database-nya berubah versi. Ini harus ada tesnya.
- Ga nambah paket baru.
