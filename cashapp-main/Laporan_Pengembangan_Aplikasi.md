# LAPORAN PENGEMBANGAN APLIKASI: CASH APP (FINANCE TRACKER PREMIUM)

Laporan ini menyajikan ringkasan komprehensif mengenai arsitektur, teknologi, struktur kode, fitur-fitur utama, serta berbagai optimasi bug yang telah diterapkan dalam pengembangan **Cash App**—sebuah aplikasi pencatatan keuangan premium berbasis Flutter dengan integrasi kecerdasan buatan (AI).

---

## 1. PENDAHULUAN
**Cash App** dirancang sebagai asisten keuangan pribadi modern berestetika tinggi (bento-grid style) yang tidak hanya mencatat aliran kas keluar-masuk, tetapi juga membantu pengguna mengelola anggaran secara cerdas. Melalui dukungan database cloud realtime, sinkronisasi kurs mata uang dunia secara dinamis, serta analisis anggaran berbasis model AI terdepan (DeepSeek & Gemini), Cash App memberikan kendali finansial penuh yang super presisi bagi penggunanya.

---

## 2. BAHASA PEMROGRAMAN & TEKNOLOGI
Aplikasi dibangun di atas fondasi teknologi berikut:

1. **Dart (Bahasa Utama - 99%)**
   Digunakan untuk seluruh komponen UI, navigasi halaman, state management, integrasi API, serta manipulasi data asinkronus (`Future`, `async/await`, `ValueNotifier`).
2. **JSON (JavaScript Object Notation)**
   Digunakan sebagai standar format pengiriman data dengan database Supabase Cloud serta pertukaran data skema anggaran rekomendasi dari model AI.
3. **Supabase (Backend-as-a-Service)**
   Mengelola autentikasi pengguna secara aman, penyimpanan cloud data transaksi, dompet, dan rencana AI budget secara terpusat dan realtime.
4. **SQLite (Penyimpanan Offline Lokal)**
   Sebagai lapisan database sekunder untuk pencadangan data offline di perangkat pengguna.
5. **OpenRouter API (DeepSeek Chat V3)**
   Model AI berbiaya efisien dengan penalaran tinggi yang digunakan untuk merancang rencana anggaran pengeluaran bulanan.
6. **Google Gemini API (Gemini 2.0 Flash)**
   Model AI multimodal super cepat untuk mengekstrak informasi total belanja secara otomatis dari foto struk belanjaan (AI Scan Resi).

---

## 3. STRUKTUR ARSITEKTUR KODE (PROYEK)
Proyek ini mengusung pola pengembangan Flutter modular di dalam folder `lib/`:

```text
lib/
├── config/
│   ├── app_config.dart          # Kunci API OpenRouter & Gemini terenkripsi
│
├── models/
│   ├── transaction.dart         # Model data Transaksi (nominal, kategori, wallet, cash-in/out)
│   └── wallet.dart              # Model data Dompet kustom (ID, nama, ikon visual, warna aksen)
│
├── helpers/
│   ├── database_helper.dart     # Manajemen database offline (SQLite)
│   ├── supabase_helper.dart     # Jembatan CRUD cloud realtime (Supabase)
│   └── spending_notifier.dart   # Logika pemantau batas aman belanja bulanan (Notifikasi Cerdas)
│
├── widgets/
│   ├── report_chart_card.dart   # Grafik garis melengkung (Line Chart) performa finansial
│   └── spending_alert_dialog.dart # Pop-up peringatan interaktif limit belanja terlampaui
│
├── pages/
│   ├── signup.dart              # Registrasi akun baru pengguna
│   ├── home.dart                # Dashboard utama (Overview, grafik performa, filter, budget UD)
│   ├── add_transaction.dart     # Formulir CRUD Transaksi & pemindaian AI struk belanja
│   ├── add_wallet.dart          # Formulir kustomisasi dan pembuatan dompet baru
│   ├── ai_planner.dart          # AI Budget Planner (kustomisasi nominal kategori presisi tinggi)
│   └── setting.dart             # Konfigurasi aplikasi (Tema gelap/terang, profil)
│
└── main.dart                    # Inisialisasi awal (Supabase, pemuatan kurs real-time, tema aplikasi)
```

---

## 4. FITUR-FITUR UTAMA YANG DIKEMBANGKAN

### A. Dashboard Finansial Bento-Style
Menyajikan panel ringkasan kekayaan bersih (Net Worth), grafik garis performa aliran kas, pintasan aksi cepat, filter transaksi instan berdasarkan dompet aktif, serta daftar riwayat transaksi terbaru yang interaktif.

### B. Sinkronisasi Kurs Mata Uang Real-Time
Aplikasi secara dinamis mengunduh kurs nilai tukar terbaru dari API global (`https://open.er-api.com/v6/latest/PHP`) pada saat awal dibuka. Nilai tukar antar mata uang (₱, $, €, £, ¥, Rp) dijamin selalu akurat mengikuti pergerakan pasar keuangan riil di dunia nyata.

### C. Manajemen Transaksi Komplit (CRUD)
Pengguna dapat menambahkan transaksi baru secara manual atau memanfaatkan **AI Scan Resi** (cukup memotret resi fisik belanja, maka nominal, tanggal, dan deskripsi akan terisi otomatis). Transaksi juga dapat diedit ulang atau dihapus dengan mudah melalui lembar opsi lembar bawah (*bottom sheet*) premium pada riwayat.

### D. AI Budget Planner Interaktif
Fitur perencanaan anggaran cerdas yang didukung AI. Pengguna menentukan pendapatan bulanan dan saving goal, lalu AI merancang anggaran belanja. Kategori budget (Food, Transport, Others) kini dapat diedit secara manual dengan mengetik nominal kustom yang otomatis memotong Saving Goal secara dinamis.

### E. Manajemen Budget Dashboard (Update & Delete)
Menyediakan lembar opsi (*bottom sheet*) kustom pada dashboard budget halaman utama. Pengguna dapat memperbarui (*edit*) batas limit budget kategori dengan validasi input angka yang aman atau menghapusnya (*delete*) sepenuhnya dengan satu sentuhan.

### F. Notifikasi Belanja Cerdas
Setiap kali transaksi baru dicatat, notifikasi cerdas akan memeriksa sisa budget aktif di latar belakang dan memicu dialog peringatan jika batas aman belanja bulanan terlampaui.

---

## 5. OPTIMASI PRESISI & PERBAIKAN BUG UTAMA (BUGFIXES)

Dalam tahapan pengembangannya, beberapa bug krusial terkait kegagalan parsing matematika dan localization berhasil diselesaikan secara tuntas:

### 1. Dukungan Locale Indonesia (Locale-Agnostic Parsing)
* **Masalah**: Pada perangkat bersistem bahasa Indonesia, angka ribuan diformat menggunakan titik (`1.000.000` bukan `1,000,000`). Fungsi pembersih lama `.replaceAll(',', '')` gagal menyaring titik sehingga nilai masukan pengguna rusak (misal input Rp 100.000 dibaca sebagai Rp 100).
* **Solusi**: Mengimplementasikan regex universal `replaceAll(RegExp(r'[^0-9]'), '')` untuk membuang seluruh karakter non-angka sebelum parsing angka. Hasil masukan kini 100% aman dan akurat pada perangkat lokal manapun.

### 2. Presisi Nominal Tanpa Degradasi (High-Precision Double)
* **Masalah**: Penyimpanan nominal ke Supabase sebelumnya dipotong paksa menggunakan string desimal `.toStringAsFixed(2)`. Saat nilai tersebut dikonversi balik dikalikan dengan kurs rate mata uang lokal berangka besar seperti Rupiah, terjadi distorsi pembulatan yang sangat kentara (misal angka input `100.000` bergeser menjadi `99.999` atau `250.000` bergeser menjadi `249.000`).
* **Solusi**: Menghapus pemotongan desimal kasar dan menyimpan nominal murni sebagai tipe data **high-precision double** presisi penuh ke cloud. Nilai nominal kini utuh mutlak tanpa kehilangan 1 rupiah pun.

### 3. Grafik Datar Default (Zero-Activity Flat Chart)
* **Masalah**: Jika database dalam kondisi kosong tanpa riwayat transaksi apa pun, grafik performa finansial memunculkan grafik bergelombang dummy yang membingungkan.
* **Solusi**: Mengganti data kosong dengan garis lurus horizontal (flat line) presisi di titik `0` yang membelah sumbu grafik secara simetris, merepresentasikan ketiadaan pengeluaran secara bersih dan profesional.

---

## 6. KESIMPULAN
Melalui implementasi struktur arsitektur modular yang rapi di Flutter, integrasi kecerdasan buatan terdepan, optimalisasi konversi mata uang dinamis, serta penyelesaian bug desimal presisi tinggi, **Cash App** telah bertransformasi menjadi sebuah aplikasi manajemen keuangan pribadi premium kelas dunia yang andal, aman, dan sangat nyaman digunakan oleh pengguna global maupun lokal Indonesia.
