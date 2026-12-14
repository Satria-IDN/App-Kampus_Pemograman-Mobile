# Panduan AI — CampusPulse Mobile (`tugas_akhir`)

Patuhi aturan berikut setiap kali menganalisis, merencanakan, atau mengubah kode pada repositori ini:

## 1. Baca Graphify Report Sebelum Perubahan Lintas Fitur
- **Selalu baca `graphify-out/GRAPH_REPORT.md` terlebih dahulu** sebelum merencanakan atau mengeksekusi perubahan yang menyentuh lebih dari satu modul/fitur (lintas fitur) atau mengubah layanan inti di `lib/core/`.
- Gunakan laporan graf tersebut untuk memetakan keterkaitan modul, dependensi, dan potensi dampak regresi sebelum mengedit file.
- Jika baru saja melakukan perubahan struktur besar dan `graphify-out/` belum terbarui, jalankan `graphify update .` agar graf lokal tetap mutakhir.

## 2. Patuhi Clean Architecture (`domain`, `data`, `presentation`) di `lib/features/`
Setiap modul fitur di bawah `lib/features/<nama_fitur>/` wajib menjaga pemisahan tanggung jawab 3 lapis:
- **`domain/`**: Entity, kontrak abstract Repository, Use Case, dan helper aturan bisnis murni (seperti `KrsHelper`, `GradeCalculator`). **Dilarang** mengimpor Flutter UI (`package:flutter/material.dart`) atau klien Supabase langsung di lapisan `domain/`.
- **`data/`**: Model serialisasi, Remote/Local DataSource yang berkomunikasi dengan Supabase/storage, implementasi Repository, serta layanan teknis (mis. `GradeExcelExporter`).
- **`presentation/`**: Layar (`screens/`) dan komponen UI (`widgets/`) Flutter. Hindari menaruh logika bisnis berat atau kueri mentah berulang langsung di widget apabila seharusnya berada di `domain/` atau `data/`.
- Layanan lintas peran tetap ditempatkan di `lib/core/` (`services/`, `constants/`, `utils/`, `widgets/`, `theme/`).

## 3. Sinkronkan Skrip SQL di `supabase/`
- Setiap perubahan skema tabel (`profiles`, `rooms`, `courses`, `course_schedules`, `enrollments`, `class_sessions`, `attendance_logs`, `dispensations`, `course_grades`), tipe enum, atau fungsi RPC (`SECURITY DEFINER`) **wajib disinkronkan dengan file migrasi SQL di folder `supabase/`**.
- Pastikan skrip SQL bersifat **idempotent** (`if not exists`, `create or replace function`, `on conflict do nothing`) agar aman dijalankan ulang di Supabase SQL Editor.
- Sertakan fallback yang aman di sisi Flutter (`data/datasources/` atau `core/services/`) bila migrasi SQL belum sempat dijalankan di environment lain, serta perbarui/tambahkan unit test di `test/` untuk setiap aturan bisnis baru.
