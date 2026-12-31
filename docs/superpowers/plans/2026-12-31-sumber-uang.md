# Sumber Uang Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline, dipilih pengguna). Pengguna yang commit dan push, jadi ga ada langkah commit.

**Goal:** Pengguna bisa liat sisa duit per sumber, yang ngikutin catetan, dan bisa mindahin uang antar sumber.

**Architecture:** Tabel baru `sources` cuma nyimpen nama dan isi awal. Isinya sekarang selalu dihitung dari isi awal + catetan, jadi edit, hapus, dan Batal otomatis bener. Pindah uang jadi `TxType.move` dengan kolom baru `move_to`.

**Spec:** `docs/superpowers/specs/2026-12-31-sumber-uang-design.md`

## Global Constraints

- Ga nambah paket. `lib/logic/` ga boleh import `package:flutter` atau `package:sqflite`.
- Isi sumber ga pernah dikirim ke Gemini. Nama sumber boleh.
- Tes ditulis dulu dan harus gagal dulu.

## Review Focus

- Database versi 1 yang ada isinya dibuka versi baru: semua catetan utuh, sumbernya kebentuk. (Task 1)
- Sumber dihapus, terus namanya dipake lagi atau ditambah lagi pake isi tertentu: isinya pas sama yang diketik. (Task 1)
- Ganti nama sumber: catetan keluar, masuk, dan dua ujung pindahan ikut ganti. (Task 1)
- `tf ke mama` dibaca AI sebagai pindah uang: masuk "cek dulu", ga kesimpen diam-diam. (Task 2)
- Edit catetan yang sumbernya udah dihapus: sumbernya tetep keliatan di dropdown, ga ilang diam-diam. (Task 3)

### Task 1: Data

**Files:** `lib/logic/models.dart`, `db.dart`, `backup.dart`; tes `db_test.dart`, `backup_test.dart`

**Produces:** `TxType.move`, `TxType.usesPot`, `Tx.moveTo`, `Tx.title`, `class Source {int id; String name; int balance}`, `Store.listSources()`, `Store.saveSource({int? id, required String name, required int balance})`, `Store.deleteSource(int id)`

- [ ] Tes gagal, implementasi, tes lolos.

### Task 2: Baca AI

**Files:** `lib/logic/parse.dart`, `gemini.dart`, `form.dart`, `tool/eval_*`; tes `parse_test.dart`, `gemini_test.dart`, `form_test.dart`

**Produces:** `ParsedTx.moveTo`, `ReviewReason.moveUnclear` (asal atau tujuan kosong, sama, atau tujuan belum ada di daftar)

- [ ] Tes gagal, implementasi, tes lolos.

### Task 3: Layar

**Files:** baru `lib/screens/money_screen.dart`, `rupiah_field.dart`; ubah `entry_screen.dart`, `home_screen.dart`, `app.dart`; tes `app_test.dart`

**Produces:** `MoneyScreen(services)`, `RupiahField`, `EntryScreen(services, entryId, type)`

- [ ] Tes gagal, implementasi, tes lolos.

### Task 4: Pasang

- [ ] Semua tes dan analyzer lolos. Salin database di HP, pasang APK, cek layarnya.
