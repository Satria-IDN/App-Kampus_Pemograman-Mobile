# CampusPulse Mobile (`tugas_akhir`)

Aplikasi mobile akademik & presensi cerdas berbasis **Android (Flutter + Supabase)** dengan 3 peran dalam 1 aplikasi (**Admin**, **Dosen**, **Mahasiswa**). Mengusung mekanisme **Dual-Guard Attendance** (QR Dinamis 30 detik HMAC-SHA256 + Geofencing Haversine & Anti-Mock GPS tervalidasi di server), **KRS Mandiri Terkunci + Bulk KRS Admin**, **Course-Centric Events**, **Mode Luring (`FR-14`)**, dan **Ekspor Laporan Nilai Excel (`.xlsx`)**.

**Mata Kuliah:** Pemrograman Mobile (Semester 5)  
**Lingkup Studi Kasus:** Fakultas Ilmu Komputer (Fasilkom) — Prodi Informatika (S1)

### Anggota Kelompok (6 Orang)
1. **Satria Wijaya** (`20240801048`)
2. **Zhabbala Mendieta Priyadi** (`20240801145`)
3. **Muhamad Alifyan Falyandra** (`20240801172`)
4. **William** (`20240801372`)
5. **Farizzi Rafli Hakim** (`20240801248`)
6. **Razy Ahmad Tharfa** (`20240801183`)

---

## Download APK Release (Android)

> **[Unduh CampusPulse-release.apk (80,5 MB)](https://github.com/Satria-IDN/App-Kampus_Pemograman-Mobile/raw/main/releases/CampusPulse-release.apk)**  
> Lokasi di repository: [`releases/CampusPulse-release.apk`](releases/CampusPulse-release.apk) • Minimum Android 8.0 (API 26)

### Akun Demo Pengujian (3 Peran)
| Peran | ID Identitas | Kata Sandi |
|---|---|---|
| **Mahasiswa** | `20240801048` | `mhs` |
| **Dosen** | `8041` | `dosen` |
| **Admin** | `ADM001` | `admin` |

---

## Getting Started

### Pertama Kali Clone
```bash
git clone https://github.com/Satria-IDN/App-Kampus_Pemograman-Mobile.git
cd App-Kampus_Pemograman-Mobile
flutter pub get
flutter run
```

### Memperbarui Kode dari `main`
```bash
git checkout main
git pull origin main
flutter pub get
```

### Menjalankan Unit Test (`23/23` Passing)
```bash
flutter test test/qr_and_cache_test.dart test/grade_calculator_test.dart test/grade_excel_exporter_test.dart test/krs_helper_test.dart
```

### Build APK Release
```bash
flutter build apk --release
```

---

## Daftar Isi Dokumentasi Artefak
1. [Bagian I — Panduan & Kerangka Laporan Tugas Akhir](#bagian-i--panduan--kerangka-laporan-tugas-akhir)
   - [BAB 1. Pendahuluan](#bab-1-pendahuluan)
   - [BAB 2. Landasan Teori & Perancangan Sistem](#bab-2-landasan-teori--perancangan-sistem)
   - [BAB 3. Implementasi Fitur & Antarmuka](#bab-3-implementasi-fitur--antarmuka)
   - [BAB 4. Pengujian Sistem](#bab-4-pengujian-sistem)
   - [BAB 5. Penutup](#bab-5-penutup)
   - [Lampiran: Panduan Pemahaman Bersama, Checklist Screenshot, & Tips Presentasi](#lampiran-panduan-pemahaman-bersama-checklist-screenshot--tips-presentasi)
2. [Bagian II — Flowchart Sistem (Master + 6 Diagram Detail)](#bagian-ii--flowchart-sistem--campuspulse-mobile)
   - [0. Flowchart Master Sistem (Global — 3 Peran)](#0-flowchart-master-sistem-global--3-peran)
   - [1. Flowchart Autentikasi, Auto-Login, Mode Luring, & Routing Peran](#1-flowchart-autentikasi-auto-login-mode-luring-fr-14--routing-peran)
   - [2. Flowchart KRS Mandiri Terkunci & Bulk KRS Admin](#2-flowchart-krs-mandiri-terkunci--bulk-krs-admin)
   - [3. Flowchart Dosen: Buka Sesi Reguler & Event + Proyektor QR](#3-flowchart-dosen-buka-sesi-reguler--event-course-centric-events--proyektor-qr)
   - [4. Flowchart Mahasiswa: Presensi Dual-Guard, Wajib Kunci KRS, & Validasi Server](#4-flowchart-mahasiswa-presensi-dual-guard-wajib-kunci-krs--validasi-penuh-server-fr-05-fr-06-fr-15)
   - [5. Flowchart Dispensasi, Kuota Alpa, Notifikasi Lokal, Penilaian, & Ekspor Excel](#5-flowchart-dispensasi-kuota-alpa-notifikasi-lokal-penilaian--ekspor-excel-xlsx)
   - [6. Diagram Arsitektur Clean Architecture (3 Lapis)](#6-diagram-arsitektur-clean-architecture-3-lapis)

---

# BAGIAN I — PANDUAN & KERANGKA LAPORAN TUGAS AKHIR

> [!TIP]
> **Cara Pakai Dokumen Ini:**  
> Bagian ini disusun sebagai **guide / kerangka laporan** (poin-poin inti + data teknis yang akurat sesuai kode aplikasi). Anggota kelompok tinggal mengembangkan kalimatnya dengan gaya bahasa sendiri dan memasukkan gambar pada setiap tanda **`[SISIPKAN GAMBAR ...]`**.

---

## BAB 1. PENDAHULUAN

### 1.1 Latar Belakang *(Poin untuk dikembangkan dengan bahasa sendiri)*
- SIAKAD konvensional biasanya hanya berupa portal web statis untuk jadwal/nilai dan belum menyelesaikan masalah perkuliahan harian di kelas.
- Masalah utama yang diangkat:
  1. **Titip absen (*proxy attendance*):** QR statis mudah difoto dan dikirim ke teman yang tidak hadir.
  2. **Manipulasi lokasi (*Mock GPS*):** absensi berbasis GPS biasa tanpa pengecekan *mock location* dan validasi server mudah diakali.
  3. **Pengelolaan KRS & kelas kurang fleksibel:** input peserta satu per satu merepotkan admin, sementara mahasiswa perlu alur KRS mandiri yang tetap terkontrol (terkunci setelah finalisasi).
  4. **Event perkuliahan (*Workshop / Kuliah Tamu*) terpisah:** kegiatan tambahan sering tidak tercatat rapi di mata kuliah terkait, padahal lokasinya bisa di dalam kampus maupun luar kampus/online.
  5. **Keterlambatan info kuota alpa & rekap nilai:** mahasiswa telat sadar kuota alpa hampir habis, dan dosen/mahasiswa butuh rekap nilai dalam format Excel (`.xlsx`).
- **Solusi:** Membangun **CampusPulse Mobile** (Android, 3 peran dalam 1 aplikasi: Admin, Dosen, Mahasiswa) dengan fitur utama **Dual-Guard Attendance**, **KRS Mandiri Terkunci + Bulk KRS**, **Course-Centric Events**, dan **Ekspor Nilai Excel**.

### 1.2 Rumusan Masalah *(Bisa dipilih 3–4 poin)*
1. Bagaimana mencegah kecurangan titip absen dan penggunaan lokasi palsu (*Mock GPS*) dengan validasi di sisi server?
2. Bagaimana mengatur alur pengelolaan KRS (Bulk KRS oleh Admin dan KRS Mandiri terkunci oleh Mahasiswa) yang terhubung langsung sebagai syarat sah presensi kelas reguler?
3. Bagaimana mengintegrasikan sesi reguler dan event mata kuliah (*Workshop / Kuliah Tamu*) dengan pilihan mode lokasi yang fleksibel?
4. Bagaimana menyediakan pemantauan kehadiran, kuota alpa, dispensasi, penilaian berbobot, ekspor Excel (`.xlsx`), serta akses jadwal saat luring (*offline*)?

### 1.3 Tujuan Proyek
- Membangun aplikasi akademik & presensi Android lintas 3 peran (**Admin**, **Dosen**, **Mahasiswa**) berbasis Flutter & Supabase.
- Menerapkan keamanan presensi **Dual-Guard** (QR dinamis 30 detik berbasis HMAC-SHA256 + Geofencing Haversine & deteksi *Mock GPS*) yang diverifikasi ulang di server.
- Menerapkan aturan akademik **KRS Terkunci** (presensi kelas reguler hanya aktif setelah KRS dikunci) serta **Ekspor Nilai Excel (`.xlsx`)**.

### 1.4 Ruang Lingkup & Batasan Sistem *(Penting dicantumkan agar jelas saat ditanya dosen)*
- **Platform:** Android minimal versi 8.0 / API 26 (`com.campuspulse.app`).
- **Fokus Fakultas/Prodi:** Prototipe difokuskan pada **1 fakultas/prodi percontohan yaitu Fasilkom (Prodi Informatika S1)** dengan mata kuliah contoh (`IF401`–`IF405`). Pemilihan 1 fakultas dilakukan agar alur bisnis inti dapat diuji mendalam dan stabil dalam waktu pengerjaan tugas akhir; secara struktur database, skema siap dikembangkan multi-fakultas di tahap berikutnya.
- **Pembuatan Akun:** Tertutup oleh Admin institusi (tidak ada registrasi publik).
- **KRS & Presensi:** Presensi **kelas reguler** mewajibkan status `krs_locked = true` (KRS sudah dikunci). Sesi **event** (*Workshop / Kuliah Tamu*) bersifat opsional/netral (tidak menambah kuota alpa) dan tetap dapat diikuti.
- **Sesi 0 Kehadiran:** Apabila dosen mengakhiri sesi dengan 0 mahasiswa hadir, sesi ditutup tanpa dihitung sebagai pertemuan sehingga tidak memicu alpa massal.

---

## BAB 2. LANDASAN TEORI & PERANCANGAN SISTEM

### 2.1 Teknologi yang Digunakan
| Komponen | Teknologi / Versi | Fungsi Utama |
|---|---|---|
| Framework & Bahasa | Flutter `3.50.2` • Dart `3.14.2` | Pengembangan aplikasi Android |
| Build Android | AGP `9.1.1` • Gradle `9.3.1` • Min SDK 26 | Kompilasi AOT Release APK |
| Backend & Database | Supabase (PostgreSQL + RPC + Realtime + Storage) | Penyimpanan data, validasi server, realtime daftar hadir, & simpan bukti izin |
| Keamanan QR & Lokasi | `crypto` (HMAC-SHA256), `mobile_scanner`, `geolocator` | QR dinamis 30 detik & Geofencing Haversine + Anti-Mock GPS |
| Penyimpanan & Latar | `flutter_secure_storage`, `shared_preferences`, `flutter_local_notifications`, `workmanager` | Sesi aman 30 hari, cache luring, pengingat kuliah, & sinkronisasi latar |
| Ekspor Laporan | `excel`, `path_provider`, `share_plus` | Pembuatan & berbagi file laporan nilai `.xlsx` |

### 2.2 Arsitektur Aplikasi (Clean Architecture — 3 Lapis)
Proyek terdiri dari **99 file kode inti** (`82` file Dart di `lib/`, `5` file uji di `test/`, dan `12` skrip SQL di `supabase/`) dengan 10 modul fitur aktif + `core`:
1. **`domain/`:** Entity, kontrak Repository, dan aturan bisnis murni (contoh: `GradeCalculator`, `KrsHelper` untuk filter angkatan, tempel NIM massal, dan deteksi bentrok jadwal).
2. **`data/`:** DataSource Supabase, implementasi Repository, dan layanan ekspor Excel (`GradeExcelExporter`).
3. **`presentation/`:** Layar & widget Flutter per peran (`AdminPanelScreen`, `LecturerDashboardScreen`, `LecturerQrProjectorScreen`, `StudentDashboardScreen`, `StudentKrsSheet`, `CourseManagementPanel`, `LecturerGradesScreen`).
4. **`core/`:** Layanan lintas peran (`QrTokenService`, `GeofenceService`, `AttendanceService`, `ClassSessionService`, `SessionService`, `OfflineCacheService`, `LocalNotificationService`, `BackgroundSync`, dan `ErrorMessageHelper`).

### 2.3 Perancangan Basis Data (9 Tabel Utama & RPC)
- **Tabel Utama:**
  1. `profiles` — akun pengguna (`identifier_id`, `name`, `role`, `password_hash`, `ipk`, `sks_total`, `krs_locked`).
  2. `rooms` — master ruangan beserta titik koordinat GPS dan `radius_meters`.
  3. `courses` — master mata kuliah, dosen pengampu, ruangan default, dan bobot nilai (`weight_tugas/kuis/uts/uas`).
  4. `course_schedules` — jadwal mingguan (hari, jam mulai, jam selesai).
  5. `enrollments` — relasi *many-to-many* KRS mahasiswa dan mata kuliah.
  6. `class_sessions` — sesi presensi (`session_type`, `event_title`, `topic`, `require_geofence`, `qr_secret`, `is_active`).
  7. `attendance_logs` — rekap kehadiran terverifikasi (`verified_distance`, `is_mocked`, unik per sesi & mahasiswa).
  8. `dispensations` — pengajuan izin/sakit beserta tautan bukti foto di *private storage bucket* `dispensations`.
  9. `course_grades` — nilai komponen mahasiswa per mata kuliah.
- **Stored Procedure / RPC (`SECURITY DEFINER`) di Server:**
  - `login_user` — verifikasi *bcrypt* di server.
  - `submit_student_krs` — simpan KRS maks. 24 SKS + otomatis kunci `krs_locked = true`.
  - `open_class_session` — validasi jadwal WIB & mode lokasi.
  - `record_attendance_secure` — verifikasi blok waktu QR, HMAC-SHA256, Haversine server, kepesertaan KRS, & anti-presensi ganda.

### 2.4 Flowchart Sistem
- **`[SISIPKAN GAMBAR 2.1: Flowchart Master Sistem CampusPulse (Global — 3 Peran)]`** *(lihat [Bagian II.0](#0-flowchart-master-sistem-global--3-peran))*
- **`[SISIPKAN GAMBAR 2.2: Flowchart Presensi Dual-Guard & Wajib Kunci KRS]`** *(lihat [Bagian II.4](#4-flowchart-mahasiswa-presensi-dual-guard-wajib-kunci-krs--validasi-penuh-server-fr-05-fr-06-fr-15))*

---

## BAB 3. IMPLEMENTASI FITUR & ANTARMUKA

> [!NOTE]
> Di setiap subbab di bawah, tulis 1–2 paragraf penjelasan dengan bahasa sendiri tentang cara kerja layarnya, lalu tempel screenshot dari HP.

### 3.1 Autentikasi & Pemisahan Peran
- Login memakai NIM/NIDN/Admin ID dengan verifikasi hash *bcrypt* di server (wajib online saat login pertama; menampilkan pesan ramah bila offline via `ErrorMessageHelper`).
- Auto-login tersimpan aman di `FlutterSecureStorage` selama **30 hari**, dialog konfirmasi saat logout, serta **Mode Luring (`FR-14`)** untuk melihat profil & jadwal saat offline setelah login tersimpan.

<table>
  <tr>
    <td align="center"><b>Gambar 3.1 — Layar Login CampusPulse</b><br/><img src="docs/screenshots/00_login.png" width="240" alt="Layar Login CampusPulse"/></td>
  </tr>
</table>

### 3.2 Fitur Admin (Master Data, Bulk KRS, Kontrol Kunci KRS, & Pencarian Akun)
- Pengelolaan titik GPS ruangan (`rooms`) beserta radius meter.
- Pengelolaan akun kampus: tambah akun, filter peran (`Semua`, `Mahasiswa`, `Dosen`, `Admin`), **pencarian berdasarkan Nama / NIM / NIDN / ID Admin**, reset kata sandi, hapus akun, dan kunci/buka kunci KRS.
- Pengelolaan mata kuliah, jadwal mingguan, dan **Bulk KRS** (cari nama/NIM, filter angkatan, tempel daftar NIM sekaligus, salin peserta dari matkul lain).
- **Kontrol Kunci KRS** (kunci/buka kunci per mahasiswa maupun *Kunci Semua / Buka Semua*) dan pantau **Log Audit**.

<table>
  <tr>
    <td align="center"><b>Gambar 3.2 — Admin Panel &amp; Titik GPS</b><br/><img src="docs/screenshots/09_admin_beranda_gps.png" width="220" alt="Admin Beranda &amp; GPS"/></td>
    <td align="center"><b>Gambar 3.3 — Kelola &amp; Cari Akun</b><br/><img src="docs/screenshots/10_admin_kelola_akun.png" width="220" alt="Admin Kelola Akun"/></td>
    <td align="center"><b>Gambar 3.4 — Tab Master Matkul</b><br/><img src="docs/screenshots/11_admin_matkul_krs.png" width="220" alt="Admin Matkul"/></td>
  </tr>
  <tr>
    <td align="center"><b>Gambar 3.5 — Bulk KRS Per Matkul</b><br/><img src="docs/screenshots/12_admin_bulk_krs.png" width="220" alt="Admin Bulk KRS"/></td>
    <td align="center"><b>Gambar 3.6 — Kontrol Kunci KRS</b><br/><img src="docs/screenshots/13_admin_kunci_krs.png" width="220" alt="Admin Kontrol Kunci KRS"/></td>
    <td></td>
  </tr>
</table>

### 3.3 Fitur Dosen (Sesi Reguler & Event, Proyektor QR, Penilaian & Excel)
- Buka Sesi/Event 1 pintu: **Reguler** (wajib sesuai jadwal WIB & Dual-Guard GPS) vs **Workshop / Kuliah Tamu** (bebas jadwal, bisa pilih mode **Lokasi Ruangan** atau **Bebas Jarak**).
- **Layar Proyektor QR:** QR berotasi tiap 30 detik (HMAC-SHA256), daftar Hadir & Belum Hadir update *realtime* (WebSocket), wajib isi **Jurnal/Materi Pertemuan** jika ada peserta hadir (jika 0 hadir ditutup tanpa dihitung pertemuan).
- Verifikasi dispensasi izin/sakit (lihat foto bukti via *Signed URL* 10 menit), input bobot & nilai mahasiswa, grafik kehadiran/nilai, dan tombol **Ekspor Excel (`.xlsx`)**.

<table>
  <tr>
    <td align="center"><b>Gambar 3.7 — Beranda Dosen</b><br/><img src="docs/screenshots/06_dosen_beranda.png" width="220" alt="Beranda Dosen"/></td>
    <td align="center"><b>Gambar 3.8 — Proyektor QR 30 Detik</b><br/><img src="docs/screenshots/07_dosen_qr_proyektor.png" width="220" alt="Proyektor QR Dinamis"/></td>
    <td align="center"><b>Gambar 3.9 — Input Nilai &amp; Excel</b><br/><img src="docs/screenshots/08_dosen_nilai_excel.png" width="220" alt="Input Nilai &amp; Excel Dosen"/></td>
  </tr>
</table>

### 3.4 Fitur Mahasiswa (KRS Mandiri Terkunci, Presensi Dual-Guard, & KHS Excel)
- **KRS Mandiri Terkunci:** Mahasiswa memilih matkul (maks. 24 SKS, deteksi bentrok jadwal), lalu menekan **Simpan & Kunci KRS**. Setelah terkunci, mahasiswa tidak bisa mengubah sendiri sampai Admin membukanya.
- **Prasyarat Presensi:** Jika KRS belum dikunci, muncul banner *"KRS Belum Dikunci"* dan presensi kelas reguler ditolak (event tetap bisa diikuti).
- **Presensi Dual-Guard:** Kamera `mobile_scanner` + cek *Mock GPS* + jarak Haversine + verifikasi server (`record_attendance_secure`).
- **Monitoring & KHS:** Kartu kuota alpa (batas 3×, warna merah jika ≥ 2), pengingat lokal (`15/30/60/120 menit`), ajukan izin/sakit, serta lihat KHS & **Ekspor Excel (`.xlsx`)**.

<table>
  <tr>
    <td align="center"><b>Gambar 3.10 — Beranda Mahasiswa</b><br/><img src="docs/screenshots/01_mhs_beranda.png" width="220" alt="Beranda Mahasiswa"/></td>
    <td align="center"><b>Gambar 3.11 — Tab Jadwal &amp; KRS</b><br/><img src="docs/screenshots/02_mhs_jadwal_krs.png" width="220" alt="Jadwal &amp; KRS Mandiri"/></td>
    <td align="center"><b>Gambar 3.12 — KRS Terkunci</b><br/><img src="docs/screenshots/03_mhs_krs_terkunci.png" width="220" alt="KRS Mandiri Terkunci"/></td>
  </tr>
  <tr>
    <td align="center"><b>Gambar 3.13 — Dual-Guard Scanner</b><br/><img src="docs/screenshots/04_mhs_scanner.png" width="220" alt="Dual-Guard Scanner Kamera"/></td>
    <td align="center"><b>Gambar 3.14 — Profil, KHS, &amp; Excel</b><br/><img src="docs/screenshots/05_mhs_profil_khs_excel.png" width="220" alt="Profil KHS &amp; Ekspor Excel"/></td>
    <td></td>
  </tr>
</table>

---

## BAB 4. PENGUJIAN SISTEM

### 4.1 Pengujian Unit Otomatis (*Unit Testing*)
Dijalankan lewat `flutter test` pada 4 file pengujian dengan hasil **23/23 test lulus (`100%`)**:
1. `test/qr_and_cache_test.dart` — token QR HMAC-SHA256, masa berlaku blok waktu, & cache luring (`FR-14`).
2. `test/grade_calculator_test.dart` — bobot nilai 100%, nilai akhir, huruf mutu `A`–`E`, & sebaran kelas.
3. `test/grade_excel_exporter_test.dart` — struktur workbook `.xlsx` laporan nilai Dosen & KHS Mahasiswa.
4. `test/krs_helper_test.dart` — ekstrak angkatan dari NIM, tempel daftar NIM massal, deteksi bentrok jadwal, aturan *presensi kelas reguler wajib KRS terkunci (event tetap boleh)*, serta `ErrorMessageHelper` (pesan ramah offline & duplikat ID).

- **`[SISIPKAN GAMBAR 4.1: Screenshot Terminal Hasil flutter test — 23/23 Passed]`** *(opsional)*

### 4.2 Pengujian Black-Box di Perangkat Fisik (APK Release `80,5 MB`)
Perangkat uji: **Samsung SM-S731B** (Android) menggunakan `app-release.apk`.

| No | Skenario Uji | Ekspektasi | Hasil |
|---|---|---|---|
| 1 | Login Online & Offline + Auto-Login 3 Peran | Masuk sesuai role; saat offline tampil pesan ramah tanpa URL server | Lulus |
| 2 | Admin Kelola Akun (Cari & Filter), Bulk KRS, & Kontrol Kunci KRS | Pencarian, filter/tempel NIM, kunci & buka kunci tersimpan ke Supabase | Lulus |
| 3 | Mahasiswa KRS Mandiri (`Simpan & Kunci`) | Tersimpan & otomatis status `TERKUNCI` (checkbox nonaktif) | Lulus |
| 4 | Aturan Wajib Kunci KRS saat Presensi Kelas | Saat belum terkunci muncul banner & presensi kelas ditolak; setelah terkunci banner hilang | Lulus |
| 5 | Dosen Buka Sesi Reguler & Event (`Bebas Jarak` / `Lokasi Ruangan`) | QR 30 detik & daftar hadir realtime berjalan normal | Lulus |
| 6 | Kamera Dual-Guard Scanner di APK Release | Kamera & deteksi GPS terbuka tanpa crash | Lulus |
| 7 | Input Nilai & Ekspor Excel (`.xlsx`) | Workbook `.xlsx` terbentuk & share sheet terbuka | Lulus |
| 8 | Mode Luring (`FR-14`) & Notifikasi Pengingat | Jadwal tetap tampil saat offline, notifikasi uji berjalan | Lulus |

---

## BAB 5. PENUTUP

### 5.1 Kesimpulan *(Poin ringkas untuk ditulis ulang)*
- Aplikasi **CampusPulse Mobile** berhasil dibangun secara kolaboratif oleh seluruh anggota tim dengan Flutter & Supabase menggunakan Clean Architecture untuk 3 peran (Admin, Dosen, Mahasiswa) dengan studi kasus Fasilkom (Prodi Informatika).
- Fitur keamanan **Dual-Guard Attendance**, aturan akademik **KRS Mandiri Terkunci + Bulk KRS Admin**, **Course-Centric Events**, **Mode Luring**, dan **Ekspor Nilai Excel (`.xlsx`)** berjalan stabil di APK Release (`80,5 MB`) dan lolos **23/23 unit test**.

### 5.2 Saran Pengembangan (*Future Work*)
- Pengembangan dukungan **multi-fakultas dan multi-prodi** dengan menambah tabel `faculties` dan `study_programs`.
- Migrasi autentikasi kustom ke **Supabase Auth (JWT)** agar *Row Level Security* (RLS) penuh dapat diterapkan di setiap tabel.
- Penambahan klaim kehadiran event eksternal (unggah sertifikat) dan *keystore* produksi untuk rilis Play Store.

---

## LAMPIRAN: PANDUAN PEMAHAMAN BERSAMA, CHECKLIST SCREENSHOT, & TIPS PRESENTASI

> [!IMPORTANT]
> **Catatan untuk Presentasi / Sidang:** Karena dosen mewajibkan **semua anggota memahami keseluruhan sistem** (tidak dibagi sekat per fitur), gunakan ringkasan di bawah agar seluruh 6 anggota bisa menjawab pertanyaan tentang bagian mana pun dari aplikasi.

### A. Ringkasan End-to-End yang Wajib Dipahami Semua Anggota
| Bagian Sistem | Cara Kerja Singkat | File Utama di Kode |
|---|---|---|
| **1. Login, Auto-Login 30 Hari, & Mode Luring** | Login memanggil RPC `login_user` (cek password hash *bcrypt* di server, wajib online), simpan sesi 30 hari di `FlutterSecureStorage`, dan simpan profil/jadwal di `OfflineCacheService` agar tetap bisa dibuka saat offline. | `auth_gate.dart`, `login_screen.dart`, `session_service.dart`, `offline_cache_service.dart`, `error_message_helper.dart` |
| **2. Admin (GPS Ruangan, Kelola Akun, Bulk KRS, & Kunci KRS)** | Admin menentukan titik koordinat + radius ruangan, mengelola & mencari akun, mengatur matkul & jadwal, menambah peserta secara massal (**Bulk KRS**: cari, angkatan, tempel NIM, salin matkul), serta **Kunci / Buka Kunci KRS** (`profiles.krs_locked`). | `admin_panel_screen.dart`, `room_management_panel.dart`, `course_management_panel.dart`, `krs_helper.dart` |
| **3. Mahasiswa KRS Mandiri Terkunci** | Mahasiswa pilih matkul maks. 24 SKS (otomatis cek bentrok jadwal). Saat klik **Simpan & Kunci KRS**, sistem menyimpan `enrollments` sekaligus mengunci `krs_locked = true`. Mahasiswa tidak bisa buka kunci sendiri — harus lewat Admin. | `student_krs_sheet.dart`, `course_remote_datasource.dart`, `supabase/krs_lock.sql` |
| **4. Dosen Buka Sesi/Event & Proyektor QR** | **Reguler**: wajib sesuai jadwal WIB & GPS ruangan. **Workshop / Kuliah Tamu**: bebas jadwal, bisa pilih mode **Lokasi Ruangan** (Dual-Guard) atau **Bebas Jarak** (luar kampus/online). Proyektor menghasilkan QR dinamis HMAC-SHA256 tiap 30 detik + daftar hadir *realtime* (WebSocket) + wajib isi jurnal pertemuan jika ada hadir (0 hadir = tidak dihitung pertemuan). | `lecturer_dashboard_screen.dart`, `lecturer_qr_projector_screen.dart`, `class_session_service.dart`, `qr_token_service.dart` |
| **5. Mahasiswa Presensi Dual-Guard + Wajib Kunci KRS** | Setelah scan QR: (1) cek format/masa berlaku QR, (2) jika **kelas reguler** wajib `krs_locked == true` (event tetap boleh), (3) jika wajib geofence cek *Mock GPS* & jarak **Haversine**, (4) kirim ke RPC `record_attendance_secure` agar server memvalidasi ulang HMAC, blok waktu, jarak, kepesertaan KRS, & anti-presensi ganda. | `student_dashboard_screen.dart`, `attendance_service.dart`, `geofence_service.dart`, `supabase/event_location_mode.sql` |
| **6. Dispensasi, Kuota Alpa, & Notifikasi** | Mahasiswa unggah bukti izin/sakit ke bucket privat (`dispensations`), dosen tinjau via *Signed URL* 10 menit. Alpa dihitung hanya dari sesi reguler terlaksana tanpa hadir & tanpa izin (batas 3×; kartu merah jika ≥ 2). Pengingat kuliah jalan di `AlarmManager` + sinkron latar `WorkManager` tiap 30 menit. | `dispensation_form_sheet.dart`, `dispensation_review_sheet.dart`, `local_notification_service.dart`, `background_sync.dart` |
| **7. Penilaian Berbobot & Ekspor Excel (`.xlsx`)** | Dosen atur bobot (Tugas, Kuis, UTS, UAS = 100%) dan input nilai; nilai akhir & huruf (`A`–`E`) dihitung otomatis oleh `GradeCalculator` dan tampil sinkron di Dosen & Mahasiswa. Keduanya bisa ekspor laporan `.xlsx` via `GradeExcelExporter` + `SharePlus`. | `grade_entities.dart`, `lecturer_grades_screen.dart`, `my_grades_section.dart`, `grade_excel_exporter.dart` |

### B. Checklist Screenshot untuk Laporan
- [x] Layar Login (`docs/screenshots/00_login.png`)
- [x] Mahasiswa: Beranda, Tab Jadwal + KRS Mandiri, KRS Terkunci, Dual-Guard Scanner, Profil / KHS + **Ekspor Excel** (`01`–`05`)
- [x] Dosen: Beranda, **Proyektor QR 30 Detik**, & **Input Nilai + Ekspor Excel** (`06`–`08`)
- [x] Admin: Beranda & Titik GPS, **Kelola & Cari Akun**, Tab **Matkul**, **Bulk KRS**, & **Kontrol Kunci KRS** (`09`–`13`)
- [ ] Contoh file `.xlsx` hasil ekspor dibuka di Excel / WPS / Google Sheets *(opsional)*
- [ ] Schema Visualizer (ERD 9 Tabel Supabase) *(opsional)*

### C. Tips Cepat Jika Ditanya Saat Presentasi
1. **Kenapa cuma 1 fakultas (Fasilkom)?**  
   *"Karena untuk lingkup tugas akhir kami fokus menyelesaikan seluruh alur inti sampai matang dan teruji (Dual-Guard, KRS terkunci, Event, Nilai Excel). Strukturnya sudah relasional sehingga mudah diperluas ke multi-fakultas cukup dengan menambah tabel fakultas/prodi."*
2. **Kenapa mahasiswa wajib kunci KRS dulu sebelum absen?**  
   *"Supaya konsisten dengan aturan akademik SIAKAD: mencegah mahasiswa absen di kelas yang belum difinalisasi KRS-nya. Jika butuh revisi, hanya Admin yang dapat membuka kunci KRS kembali."*
3. **Kenapa QR diganti tiap 30 detik dan tetap butuh GPS?**  
   *"QR 30 detik (HMAC-SHA256) mencegah foto QR dibagikan ke teman, sedangkan GPS + Haversine + Anti-Mock memastikan pemindai benar-benar berada di radius ruangan. Keduanya divalidasi ulang di server."*
4. **Kenapa login awal tidak bisa offline padahal ada Mode Luring?**  
   *"Demi keamanan, verifikasi sandi (bcrypt) dilakukan di server Supabase sehingga login awal wajib online. Setelah login berhasil, sesi aman tersimpan 30 hari dan profil/jadwal di-cache secara lokal sehingga pengguna bisa tetap membuka jadwal saat offline (Mode Luring)."*
5. **Siapa yang mengerjakan bagian X?**  
   *"Kami mengerjakan aplikasi ini secara kolaboratif lewat Git dan review bersama sehingga seluruh anggota tim memahami alur penuh dari autentikasi, database Supabase, sampai fitur Admin, Dosen, dan Mahasiswa."*

---

# BAGIAN II — FLOWCHART SISTEM — CAMPUSPULSE MOBILE

Berisi **1 Flowchart Master (Global)** untuk gambaran menyeluruh serta **6 Diagram Detail** yang mencakup seluruh fitur terbaru **CampusPulse Mobile** (Versi 2.1).

## 0. Flowchart Master Sistem (Global — 3 Peran)

```mermaid
flowchart TD
    Start(["Mulai Aplikasi CampusPulse"]) --> Init["Inisialisasi Supabase, Notifikasi Lokal, & Cache Luring"]
    Init --> CheckSession{"Sesi Login Tersimpan & Valid?"}

    CheckSession -- "Tidak" --> Login["Layar Login (NIM / NIDN / Admin ID + Bcrypt Server)"]
    Login --> AuthOK{"Login Berhasil?"}
    AuthOK -- "Tidak" --> Login
    AuthOK -- "Ya" --> RoleCheck{"Cek Peran (Role)"}

    CheckSession -- "Ya" --> SyncCheck{"Online?"}
    SyncCheck -- "Ya" --> SyncProfile["Sinkronisasi Profil, Status KRS, & Data Terbaru"] --> RoleCheck
    SyncCheck -- "Tidak" --> OfflineMode["Muat Profil & Jadwal dari Mode Luring (FR-14)"] --> RoleCheck

    RoleCheck -- "Admin" --> A1["Admin Panel"]
    A1 --> A2["Kelola GPS Ruangan, Master Matkul & Bulk KRS, Kontrol Kunci KRS, Kelola & Cari Akun"]
    A2 --> A3["Pantau Log Audit Aktivitas Sistem"]

    RoleCheck -- "Dosen" --> D1["Dasbor Dosen"]
    D1 --> D2["Buka Sesi Reguler / Event (Dual-Guard atau Bebas Jarak)"]
    D2 --> D3["Proyektor QR Dinamis 30 Detik + Pantau Kehadiran Realtime"]
    D3 --> D4["Verifikasi Dispensasi, Input Nilai & Bobot, Grafik, & Ekspor Excel (.xlsx)"]

    RoleCheck -- "Mahasiswa" --> M1["Dasbor Mahasiswa"]
    M1 --> M2["KRS Mandiri (Pilih Matkul <=24 SKS & Kunci KRS Otomatis)"]
    M2 --> M3["Scan QR Dinamis (Kelas Reguler Wajib KRS Terkunci; Event Bebas)"]
    M3 --> M4["Jadwal, Riwayat Hadir/Alpa/Event, Dispensasi, KHS + Ekspor Excel (.xlsx)"]

    A3 --> Logout{"Logout?"}
    D4 --> Logout
    M4 --> Logout
    Logout -- "Tidak" --> RoleCheck
    Logout -- "Ya" --> Clear["Hapus Sesi Secure Storage"] --> End(["Selesai"])
```

---

## 1. Flowchart Autentikasi, Auto-Login, Mode Luring (FR-14), & Routing Peran

```mermaid
flowchart TD
    A(["Mulai Aplikasi"]) --> B["Inisialisasi Supabase, Notifikasi Lokal, dan WorkManager"]
    B --> C["AuthGate: Baca Sesi di FlutterSecureStorage"]
    C --> D{"Sesi Tersimpan & Belum Kedaluwarsa (<= 30 hari)?"}

    D -- "Tidak" --> E["Tampilkan Layar Login (CampusPulse Gateway)"]
    E --> F["Input NIM / NIDN / Admin ID & Kata Sandi"]
    F --> G["Panggil RPC login_user (Verifikasi Hash Bcrypt di Server)"]
    G --> H{"Kredensial Valid?"}
    H -- "Tidak" --> I["Tampilkan Pesan Error Ramah (ErrorMessageHelper)"] --> E
    H -- "Ya" --> J["Simpan Sesi ke Secure Storage & Profil ke Cache Luring"]
    J --> K{"Cek Role Pengguna"}

    D -- "Ya" --> L["Ambil Profil Terbaru dari Tabel profiles"]
    L --> M{"Koneksi Internet Berhasil?"}
    M -- "Ya" --> N{"Akun Masih Aktif di Database?"}
    N -- "Tidak" --> O["Hapus Sesi Lokal"] --> E
    N -- "Ya" --> P["Perbarui Cache Profil Luring"] --> K
    M -- "Tidak (Offline)" --> Q["Muat Profil & Jadwal dari OfflineCacheService (Mode Luring)"]
    Q --> K

    K -- "admin" --> R["Admin Panel (Ruangan GPS, Matkul & Bulk KRS, Kunci KRS, Cari/Kelola Akun, Log Audit)"]
    K -- "dosen" --> S["Dasbor Dosen (Sesi/Event, QR Proyektor, Nilai & Excel, Dispensasi, Grafik)"]
    K -- "mahasiswa" --> T["Dasbor Mahasiswa (Beranda, KRS Mandiri, Scan QR, Jadwal, Riwayat, KHS & Excel)"]
```

---

## 2. Flowchart KRS Mandiri Terkunci & Bulk KRS Admin

```mermaid
flowchart TD
    subgraph ADM["Sisi Admin (Tab Matkul & Kelola Akun)"]
        A1["Admin Buka Tab Matkul"] --> A2{"Pilih Pengelolaan KRS"}
        A2 -- "Bulk KRS Per Matkul" --> A3["Cari Nama/NIM, Filter Angkatan, Tempel Daftar NIM, atau Salin Peserta Matkul Lain"]
        A3 --> A4["Simpan Peserta Massal ke Tabel enrollments"]
        A2 -- "Kontrol Kunci KRS" --> A5["Lihat Status Terkunci/Terbuka Seluruh Mahasiswa"]
        A5 --> A6["Klik Kunci / Buka Kunci Per Mahasiswa atau Kunci Semua / Buka Semua"]
        A6 --> A7["Perbarui profiles.krs_locked di Supabase"]
    end

    subgraph MHS["Sisi Mahasiswa (Tab Jadwal -> KRS Mandiri / Banner Beranda)"]
        M1(["Mahasiswa Buka KRS Mandiri"]) --> M2["Muat Daftar Matkul, Enrollments, & Status krs_locked"]
        M2 --> M3{"Status krs_locked == true?"}
        M3 -- "Ya (Terkunci)" --> M4["Tampilkan Mode Baca Saja (Checkbox Nonaktif)"]
        M4 --> M5["Tombol Info: KRS Terkunci (Minta Admin Buka Kunci)"]
        M3 -- "Tidak (Terbuka)" --> M6["Mahasiswa Centang Mata Kuliah yang Diambil"]
        M6 --> M7{"Total SKS <= 24 SKS?"}
        M7 -- "Tidak" --> M8["Tolak Penambahan & Tampilkan Peringatan Maksimal 24 SKS"] --> M6
        M7 -- "Ya" --> M9["Cek Bentrok Jadwal Otomatis (KrsHelper)"]
        M9 --> M10["Klik Simpan & Kunci KRS + Dialog Konfirmasi"]
        M10 --> M11["Panggil RPC submit_student_krs (dengan Fallback Aman)"]
        M11 --> M12["Simpan enrollments + Otomatis Set profiles.krs_locked = true"]
        M12 --> M13["Banner Peringatan Hilang -> Presensi Kelas Reguler Aktif"]
    end

    A7 -. "Admin Buka Kunci (krs_locked = false) untuk Revisi" .-> M3
```

---

## 3. Flowchart Dosen: Buka Sesi Reguler & Event (Course-Centric Events) + Proyektor QR

```mermaid
flowchart TD
    A(["Dosen di Beranda / FAB QR"]) --> B["Buka Sheet Terpadu: Buka Sesi / Event"]
    B --> C["Langkah 1: Pilih Kategori Sesi"]
    C --> D{"Kategori Dipilih?"}

    D -- "Reguler" --> E["Filter Matkul: Cek Jadwal Hari & Jam WIB (-15 mnt s/d Selesai)"]
    E --> F["Pilih Mata Kuliah (Mode Lokasi Terkunci: Dual-Guard GPS)"]
    F --> G["Validasi GPS Dosen terhadap Titik & Radius Ruangan"]

    D -- "Workshop / Kuliah Tamu" --> H["Langkah 2: Isi Judul Event (Wajib min. 3 karakter)"]
    H --> I["Langkah 3: Pilih Mode Lokasi Presensi"]
    I --> J{"Mode Lokasi Event?"}
    J -- "Lokasi Ruangan (Dual-Guard)" --> K["Langkah 4: Pilih Mata Kuliah Induk (Bebas Jam Jadwal)"]
    K --> G
    J -- "Bebas Jarak (Luar Kampus / Online)" --> L["Langkah 4: Pilih Mata Kuliah Induk (Bebas Jam & Bebas Jarak)"]
    L --> M["Panggil RPC open_class_session (require_geofence = false)"]

    G --> N{"Dosen di Dalam Radius Ruangan & Bukan Mock GPS?"}
    N -- "Tidak" --> O["Tampilkan Dialog Di Luar Radius (Jarak, Batas, Selisih)"] --> Z1(["Batal Buka Sesi"])
    N -- "Ya" --> P["Panggil RPC open_class_session (require_geofence = true)"]

    M --> Q{"Server Mengizinkan Sesi?"}
    P --> Q
    Q -- "Tidak" --> R["Tampilkan Pesan Penolakan Server"] --> Z1
    Q -- "Ya" --> S["Masuk Layar Proyektor QR (Immersive, Wakelock, Auto-Rotasi)"]

    S --> T["Hasilkan QR Dinamis v2 (HMAC-SHA256 + qr_secret, Rotasi tiap 30 Detik)"]
    T --> U["Dengarkan Supabase Realtime: Tab Hadir & Belum Hadir Update Otomatis"]

    U --> V{"Aksi Dosen?"}
    V -- "Kembali / Tutup Layar Saja" --> W["Kembali ke Beranda (Sesi Tetap Aktif & Bisa Dilanjutkan)"]
    V -- "Akhiri Sesi" --> X{"Ada Minimal 1 Mahasiswa Hadir?"}
    X -- "Ya" --> Y["Wajib Isi Jurnal / Materi Pertemuan (min. 3 karakter)"]
    Y --> AA["Simpan topic & Tutup Sesi (is_active = false)"]
    X -- "Tidak (0 Hadir)" --> AB["Tutup Sesi Tanpa Dihitung Pertemuan / Alpa"]
    AA --> Z2(["Selesai"])
    AB --> Z2
```

---

## 4. Flowchart Mahasiswa: Presensi Dual-Guard, Wajib Kunci KRS, & Validasi Penuh Server (FR-05, FR-06, FR-15)

```mermaid
flowchart TD
    A(["Mahasiswa Ketuk Presensi QR"]) --> B["Buka Pemindai Kamera (mobile_scanner)"]
    B --> C["Pindai QR Dinamis dari Layar Proyektor Dosen"]
    C --> D["Tutup Scanner & Validasi Masa Berlaku Payload QR"]
    D --> E{"Format & Blok Waktu QR Valid?"}
    E -- "Tidak" --> F["Tampilkan Error: QR Tidak Valid / Kedaluwarsa"] --> Z1(["Selesai"])

    E -- "Ya" --> G["Ambil Data Sesi (session_type, require_geofence, target_lat, target_lng, radius)"]
    G --> G1{"Apakah Sesi Kelas Reguler?"}
    G1 -- "Ya (Reguler)" --> G2["Cek Status profiles.krs_locked di Supabase"]
    G2 --> G3{"KRS Sudah Dikunci (krs_locked == true)?"}
    G3 -- "Tidak" --> G4["Tolak Presensi & Tampilkan Dialog Arahkan ke KRS Mandiri"] --> Z1
    G3 -- "Ya" --> H
    G1 -- "Tidak (Event: Workshop / Kuliah Tamu)" --> H

    H{"Sesi Wajib Geofence? (Reguler atau Event Lokasi Ruangan)"}

    H -- "Ya (Dual-Guard)" --> I["Ambil Koordinat GPS Perangkat & Cek Mock GPS"]
    I --> J{"Terdeteksi Mock GPS?"}
    J -- "Ya" --> K["Tolak Presensi: Lokasi Palsu Terdeteksi"] --> Z1
    J -- "Tidak" --> L["Hitung Jarak Haversine terhadap Titik Ruangan"]
    L --> M{"Jarak <= Radius Ruangan?"}
    M -- "Tidak" --> N["Tampilkan Dialog & Notifikasi Di Luar Radius (Jarak, Batas, Selisih)"] --> Z1
    M -- "Ya" --> O["Kirim ke AttendanceService -> RPC record_attendance_secure"]

    H -- "Tidak (Event Bebas Jarak)" --> O

    O --> P["Validasi Server (PostgreSQL SECURITY DEFINER)"]
    P --> Q["Cek Sesi Aktif + Blok Waktu QR (T atau T-1) + Cocokkan Token HMAC-SHA256"]
    Q --> R{"Jika Wajib Geofence: Server Hitung Ulang Jarak Haversine <= Radius?"}
    R -- "Gagal" --> S["Server Tolak Presensi (QR Kedaluwarsa / Tidak Valid / Di Luar Radius)"] --> Z1
    R -- "Lolos" --> T["Cek Kepesertaan KRS (enrollments) & Cegah Presensi Ganda"]
    T --> U{"Valid?"}
    U -- "Tidak" --> V["Tampilkan Alasan Penolakan (Bukan Peserta KRS / Sudah Hadir)"] --> Z1
    U -- "Ya" --> W["Simpan ke attendance_logs (Trigger Realtime ke Layar Dosen)"]
    W --> X["Tampilkan Notifikasi Sukses & Perbarui Dasbor Mahasiswa"] --> Z2(["Selesai"])
```

---

## 5. Flowchart Dispensasi, Kuota Alpa, Notifikasi Lokal, Penilaian, & Ekspor Excel (`.xlsx`)

```mermaid
flowchart LR
    subgraph S1["Alur Dispensasi & Kalkulator Alpa"]
        D1["Mahasiswa Ajukan Izin / Sakit + Foto Bukti (Private Bucket)"] --> D2["Dosen Terima Notifikasi Lonceng & Tinjau Bukti (Signed URL 10 mnt)"]
        D2 --> D3{"Keputusan Dosen"}
        D3 -- "Disetujui" --> D4["Tanggal Tersebut Dihitung Izin / Sakit (Bukan Alpa)"]
        D3 -- "Ditolak" --> D5["Tetap Dihitung Alpa jika Tidak Hadir di Sesi Reguler"]
        D4 --> D6["Kalkulator Alpa: Reguler Terlaksana Tanpa Hadir & Tanpa Izin"]
        D5 --> D6
        D6 --> D7{"Jumlah Alpa >= 2?"}
        D7 -- "Ya" --> D8["Kartu Matkul Merah (Critical) + Alarm Prioritas Tinggi & Pengingat 07.00 WIB"]
        D7 -- "Tidak" --> D9["Status Kehadiran Aman"]
    end

    subgraph S2["Alur Notifikasi & Sinkronisasi Latar"]
        N1["Mahasiswa Pilih Jeda Pengingat (15 mnt / 30 mnt / 1 jam / 2 jam)"] --> N2["AlarmManager Jadwalkan Pengingat Kuliah Mingguan (Tetap Aktif Saat App Tutup/Reboot)"]
        N3["WorkManager Jalan Tiap 30 Menit (Saat Online)"] --> N4["Tarik Data Terbaru -> Perbarui Jadwal Alarm & Peringatan Alpa"]
    end

    subgraph S3["Alur Penilaian, Grafik, & Ekspor Excel (.xlsx)"]
        G1["Dosen Atur Bobot (Tugas, Kuis, UTS, UAS = 100%) & Input Nilai"] --> G2["Hitung Otomatis Nilai Akhir, Huruf (A-E), Sebaran, & IPK"]
        G2 --> G3["Tampil Sinkron di Dosen (Nilai & Rincian Matkul) dan Mahasiswa (Profil / KHS)"]
        G3 --> G4["Ketuk Tombol Ekspor Excel (.xlsx)"]
        G4 --> G5["GradeExcelExporter Bangun Workbook (.xlsx) di Cache Sementara"]
        G5 --> G6["Buka Share Sheet Android (SharePlus) -> Simpan / Bagikan File Excel"]
    end
```

---

## 6. Diagram Arsitektur Clean Architecture (3 Lapis)

```mermaid
flowchart TB
    subgraph P["Presentation Layer (UI & State)"]
        P1["Screens: Login, AuthGate, AdminPanel, LecturerDashboard, StudentDashboard, QrProjector, CourseDetail, Grades"]
        P2["Widgets: StudentKrsSheet, CourseManagementPanel (Bulk KRS & Kunci KRS), MyGradesSection, SimpleCharts, DispensationSheets"]
    end

    subgraph D["Domain Layer (Aturan Bisnis Murni)"]
        D1["Entities: User, Room, Course, Schedule, StudentKrsState, StudentOverview, LecturerOverview, Dispensation, Grade"]
        D2["Use Cases & Pure Helpers: KrsHelper (Angkatan/NIM/Bentrok), GradeCalculator, CourseUseCases, GetOverview, ReviewDispensation"]
    end

    subgraph DT["Data & Core Services Layer"]
        DT1["Remote DataSources, Repository Implementations, & GradeExcelExporter (.xlsx + SharePlus)"]
        DT2["Core Services: QrTokenService (HMAC), GeofenceService (Haversine), ClassSessionService, AttendanceService (KRS Guard), ErrorMessageHelper"]
        DT3["Local Services: SessionService (SecureStorage), OfflineCacheService, LocalNotificationService, BackgroundSync"]
    end

    subgraph BE["Backend Supabase (PostgreSQL + Realtime + Storage)"]
        BE1["Tables: profiles (+ krs_locked), rooms, courses, course_schedules, enrollments, class_sessions (+ require_geofence), attendance_logs, dispensations, course_grades"]
        BE2["RPC Functions (SECURITY DEFINER): login_user, submit_student_krs, open_class_session, record_attendance_secure, admin_reset_user_password"]
        BE3["Supabase Realtime (WebSocket) & Private Storage Bucket (dispensations)"]
    end

    P --> D
    D --> DT
    DT --> BE
```
