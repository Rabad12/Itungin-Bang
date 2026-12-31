# PRD: Itungin Bang

*Nama sementara, diambil dari nama folder. Tanda **[usulan]** = keputusan Claude, bukan permintaan lo. Coret aja kalo ga cocok.*

## Context

Lo pengen tau duit lo borosnya di mana, tapi nyatet pengeluaran biasanya ribet karena harus ngisi form. Di aplikasi ini lo cukup ngetik `indomaret 80K gopay` atau foto struknya, terus AI yang ngubah jadi catetan rapi. Hasilnya: list pemasukan/pengeluaran, grafik per kategori, dan tabungan yang dipisah per tujuan.

Aplikasinya buat lo sendiri dulu, tapi open source supaya orang lain bisa make. Repo masih kosong, jadi semuanya dibikin dari nol.

## Tujuan

1. Nyatet secepet ngirim chat: satu kolom ketik atau sekali foto, tanpa form.
2. Sekali buka grafik, langsung keliatan kategori paling boros bulan ini.
3. Tiap pos tabungan keliatan isinya dan sisa menuju target.
4. Orang lain bisa pasang APK, masukin kunci Gemini sendiri, langsung jalan.

**Ga boleh kejadian:** nominal salah masuk diam-diam, ketikan ilang karena offline, atau data keuangan kekirim ke tempat lain selain Gemini.

**Ga masuk versi 1:** iPhone, saldo per rekening/e-wallet, login dan sinkron antar HP, budget/limit bulanan, beberapa foto buat satu struk, nyimpen foto struk, baca notifikasi, widget, catetan rutin otomatis, mata uang selain rupiah.

## Keputusan yang udah lo ambil

| Soal | Pilihan lo | Yang ga dipilih, dan bedanya |
|---|---|---|
| Bentuk | Native, Android dulu | Web di home screen: gratis di iPhone juga, tapi data kurang terjamin. Native dua-duanya: butuh akun Apple US$99/tahun |
| Tech | Flutter | Expo: laptop ga perlu Android SDK, tapi aplikasinya lebih berat. Kotlin: paling enteng, tapi iPhone harus bikin ulang |
| Baca ketikan | Semua lewat AI | Gabungan aturan + AI: bisa offline, kode lebih banyak. Tanpa AI: gratis, tapi lemah buat kalimat bebas |
| AI | Gemini, kunci milik masing-masing pengguna | Claude Haiku: harus isi saldo. Dua-duanya: dua sambungan yang harus dirawat |
| Data | Di HP aja, open source | - |
| Tabungan | Pos per tujuan | Saldo per rekening asli: top up dan transfer harus dicatet juga |
| Kategori | Bisa diketik di depan; kalo ga diketik, AI yang nebak | - |
| Simpan ketikan | Langsung, kecuali ragu | Selalu cek dulu; selalu langsung |
| Foto struk | Kecatet tiap barang dan harganya | Totalnya aja: lebih cepet dicek, tapi ga keliatan beli apa |

## Fitur

### 1. Catet (layar utama)

```
┌──────────────────────────────┐
│ < Desember 2026 >            │
│ Masuk 5.000.000              │
│ Keluar 3.240.000             │
│ Ditabung 500.000             │
│ HARI INI                     │
│ Indomaret            -80.000 │
│ Belanja · GoPay              │
│ ⏳ "kopi 25k ovo"   nunggu   │
│ ⚠ "makan cepek"     cek dulu │
│ ┌──────────────────────────┐ │
│ │📷│ indomaret 80K gopay ➤ │ │
│ └──────────────────────────┘ │
└──────────────────────────────┘
```

| Ketikan | Hasil |
|---|---|
| `indomaret 80K gopay` | Keluar 80.000, Indomaret, GoPay, kategori ditebak AI: Belanja |
| `jajan indomaret 80K gopay` | Keluar 80.000, Indomaret, GoPay, kategori **Jajan** |
| `belanja rita 120k bca` | Keluar 120.000, Rita, BCA, kategori **Belanja** |
| `gaji 5jt bca` | Masuk 5.000.000, Gaji, BCA |
| `kemaren bensin 50rb cash` | Keluar 50.000, Transport, tanggal kemarin |
| `kopi 25k ovo, parkir 5k cash` | Dua catetan **[usulan]** |
| `nabung 500k liburan` | Pos Liburan +500.000 |
| `ambil 200k dana darurat` | Pos Dana Darurat -200.000 |

- Ketikan **disimpen ke HP dulu**, baru dikirim ke AI.
- Abis masuk list, muncul tombol **Batal** sebentar. Batal ngapus semua catetan dari ketikan itu.
- Tombol **+** buat ngisi sendiri lewat form, tanpa AI dan tanpa kunci Gemini. Ga ada yang dikirim ke Google.
- Ketuk catetan buat edit atau hapus.
- **Cek dulu** muncul kalo salah satu ini kejadian:
  - AI bilang ragu.
  - Nominal dari AI ga sama dengan angka mana pun di ketikan. Ini dicek HP, bukan AI. Contoh: `cepek`, atau `2 kopi 25k` yang dibaca 50.000.
  - Nominal di bawah Rp1.000, misal `indomaret 80`.
  - Kategori yang diketik belum ada.
  - Nama pos tabungan ga ada, atau ngambil lebih dari isinya.
- Selama belum dicek, ketikan itu **ga ikut dihitung** di total dan grafik.
- **Kategori yang diketik selalu menang** dari tebakan AI dan dari koreksi yang diinget. HP ikut ngecek: kalo ketikan diawali nama kategori yang ada, kategori itu yang dipake.
- Kategori yang diketik cuma berlaku buat catetan itu. Jadi Indomaret bisa Jajan hari ini dan Belanja besok **[usulan]**.
- Kalo kata depannya kayak kategori tapi belum ada, misal `skincare guardian 100k`, muncul cek dulu: "Bikin kategori Skincare?" **[usulan]**.
- Koreksi kategori lewat edit diinget: kalo Indomaret pernah lo ganti ke "Jajan", berikutnya otomatis Jajan **[usulan]**.

### 2. Foto struk

```
┌───────── CEK DULU ───────────┐
│ Indomaret · 30 Des · GoPay   │
│ Sabun                 30.000 │
│   Belanja                    │
│ Kopi x2               20.000 │
│   Makan & minum              │
│ Rokok                 30.000 │
│   Lainnya                    │
│ + Barang                     │
│ Selisih (diskon/pajak)     0 │
│ TOTAL                 80.000 │
│ [ Batal ]         [ Simpan ] │
└──────────────────────────────┘
```

- Ketuk 📷 → **kamera atau galeri**. Struk kertas dan screenshot bukti bayar sama-sama bisa **[usulan]**.
- Bisa ditambah ketikan, misal foto + `gopay` buat cara bayarnya, atau foto + `jajan` buat nyamain kategori semua barang **[usulan]**.
- Foto **selalu dicek dulu** sebelum kesimpen, soalnya HP ga bisa nyocokin nominal foto kayak ketikan **[usulan]**.
- Semua barang, harga, kategori, dan total bisa diedit di layar ini.
- Di list tetep **satu baris** (Indomaret -80.000). Ketuk buat liat barangnya.
- **Tiap barang punya kategori sendiri**, dan grafik ngikutin kategori barang **[usulan]**.
- Kalo jumlah barang ga sama dengan total, **selisihnya ditandain**. Bisa jadi diskon/pajak, bisa jadi salah baca. Kalo tetep disimpen, selisihnya masuk kategori utama struk.
- Bukti bayar yang ga ada daftar barangnya jadi catetan biasa.
- Fotonya dihapus dari aplikasi abis disimpen atau dibatalin. Foto asli di galeri ga disentuh.

### 3. Kalo AI ga bisa dipake

Berlaku buat ketikan dan foto.

| Keadaan | Yang terjadi |
|---|---|
| Offline / Gemini error | Tetep ⏳, dicoba lagi pas aplikasi dibuka, pas nyatet lagi, atau pas ⏳ diketuk |
| Jatah harian abis | Tetep ⏳, ada pesan "jatah Gemini abis, dicoba lagi nanti" |
| Kunci salah / belum ada | Tetep ⏳, diarahin ke Pengaturan |
| Ga mau nunggu | Ketuk ⏳ → isi manual pake form edit yang sama |

`kemaren` dihitung dari waktu lo **ngetik**, bukan waktu AI baca.

### 4. Grafik

- Batang per kategori buat bulan yang dipilih, urut dari yang paling boros, plus nominal dan persennya.
- **Keluar dari mana** dan **Masuk ke mana**: batang per tempat uang (GoPay, Jago, BCA, Tunai), dipisah antara pengeluaran dan pemasukan. `dompet`, `cash`, dan `tunai` dihitung satu: **Tunai**.
- Naik/turun tiap kategori dibanding bulan sebelumnya **[usulan]**.
- Ketuk kategori → list catetannya.
- Pemasukan vs pengeluaran 6 bulan terakhir **[usulan]**.
- Nabung **ga dihitung** pengeluaran, ambil tabungan **ga dihitung** pemasukan.

### 5. Tabungan

- Bikin, ganti nama, dan hapus pos. Target nominal opsional.
- Tiap pos nampilin isi, target, persen, dan riwayat.
- Pos yang masih ada isinya ga bisa dihapus sebelum dikosongin **[usulan]**.
- Beli sesuatu dari tabungan = dua catetan: `ambil 3jt laptop, beli laptop 3jt bca`.

### 6. Pengaturan

- **Kunci Gemini:** link cara bikinnya, tombol tes, dan peringatan jelas: *"Di jatah gratis, ketikan dan foto lo bisa dipake Google buat ngembangin produknya. Tutupin nama atau nomor kartu di struk."*
- **Kategori** bisa ditambah, diganti nama, dihapus (catetannya pindah ke Lainnya). Bawaan:
  - Keluar: Makan & minum, Jajan, Belanja, Transport, Tagihan, Hiburan, Kesehatan, Lainnya
  - Masuk: Gaji, Lainnya
- **Backup:** ekspor/impor satu file JSON. Impor **ngganti semua data**, jadi filenya diperiksa dulu dan lo dimintain konfirmasi. Kunci Gemini dan foto yang masih nunggu ga ikut diekspor.

## Teknis (keputusan Claude)

- **Flutter (Dart)**, pilihan lo: enteng di HP, dan iPhone bisa nyusul dari kode yang sama. Data di `sqflite`, kunci di `flutter_secure_storage`, foto lewat `image_picker` yang langsung ngecilin ke 1600 px.
- Grafik batang dibikin dari widget biasa, tanpa library grafik.
- **Gemini:** panggil langsung dari HP, kunci lewat header `x-goog-api-key`, balasan dipaksa ikut skema JSON (`response_format`). Hasilnya tetep divalidasi di HP. Tiap panggilan pake `store: false`, soalnya default-nya disimpen di server Google.
- **Model:** mulai dari Gemini 3.5 Flash-Lite. Dokumentasinya bilang bisa skema JSON dan gambar, tapi akurasi dan jatah gratisnya **belum kebukti**, jadi dites paling awal. Cadangannya Gemini 3.8 Flash.
- **Yang dikirim ke Gemini:** ketikan, foto struk, tanggal, daftar kategori, nama pos, dan cara bayar yang pernah dipake. Riwayat dan total ga dikirim.
- Backup otomatis Android ke akun Google **dimatiin**, sesuai mau lo "di HP aja". Artinya, uninstall atau HP ilang tanpa ekspor = data ilang.
- **Distribusi:** APK lewat GitHub Releases, lisensi MIT. Kunci tanda tangan APK harus disimpen baik-baik dan ga boleh masuk repo, soalnya tanpa itu versi baru ga bisa nimpa yang lama.

**Bentuk data** (nominal selalu bilangan bulat rupiah):

| Tabel | Isi |
|---|---|
| `entries` | Ketikan asli, lokasi foto sementara, waktu nyatet, status (`pending` / `review` / `done`), hasil AI yang belum dicek |
| `transactions` | `entry_id`, jenis (`expense` / `income` / `save` / `withdraw`), nama, nominal, tanggal, kategori, cara bayar, pos, tanda kategori dikoreksi |
| `items` | `transaction_id`, nama barang, harga (total per baris), kategori |
| `categories` | Nama, jenis (keluar/masuk) |
| `pots` | Nama, target |

Isi pos dihitung dari `transactions`, dan selisih struk dihitung dari total dikurangi `items`. Dua-duanya ga disimpen terpisah. Nyimpen catetan dan ngubah status jadi `done` dilakukan dalam satu transaksi database, supaya percobaan ulang ga bikin catetan dobel.

**File utama:** `lib/logic/` (nominal, aturan simpan/cek, Gemini, database, antrean, backup), `lib/device/` (kunci, foto), dan satu file per layar di `lib/screens/`.

## Urutan pengerjaan

1. **Tes Gemini:** sekitar 30 ketikan asli bahasa Indonesia, plus 10 foto struk asli, buat mastiin model dan jatah gratisnya.
2. **Catet:** ketik → AI → list, termasuk ⏳, cek dulu, Batal, dan edit. Dari sini udah bisa dipake harian.
3. **Foto struk.**
4. **Tabungan.**
5. **Grafik.**
6. **Backup, README, rilis APK.**

## Cara ngeceknya

- **Tes otomatis:** pencocokan nominal (`80K`, `80rb`, `5jt`, `1,5jt`, `80.000`, `cepek`), kategori yang diketik ngalahin tebakan AI, validasi hasil AI, total bulanan, isi pos, grafik struk campur kategori (jumlahnya harus sama dengan total struk), dan ekspor → impor balik identik.
- **Tes AI:** dari 30 ketikan, minimal 28 bener semua kolomnya, dan **nol** nominal salah yang kesimpen tanpa cek dulu. Dari 10 struk, minimal 8 totalnya bener, dan tiap jumlah barang yang ga cocok harus ketandain.
- **Di HP Android asli:**
  1. Pasang APK, masukin kunci, ketik `indomaret 80K gopay`, cek list dan grafik. Ulangi pake `jajan indomaret 80K gopay`: masuk Jajan, bukan Belanja.
  2. Nyalain mode pesawat, nyatet, tutup aplikasi, nyalain internet, buka lagi: catetan kebaca sekali, ga dobel.
  3. `nabung 500k liburan`: isi pos naik, total pengeluaran tetep.
  4. Foto struk Indomaret: barang dan harga muncul, ga ada yang kesimpen sebelum Simpan, dan grafik kebagi per kategori barang.
  5. Ekspor, uninstall, pasang lagi, impor: data balik semua.
