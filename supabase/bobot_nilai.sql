-- ============================================================
-- Bobot nilai dinamis: ditentukan dosen per mata kuliah (dalam persen).
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
--
-- Bobot bawaan 20/10/30/40. Total harus tepat 100.
-- Komponen berbobot 0 berarti tidak dipakai dan tidak wajib diisi.
-- ============================================================

alter table public.courses
  add column if not exists weight_tugas numeric(5,2) not null default 20,
  add column if not exists weight_kuis  numeric(5,2) not null default 10,
  add column if not exists weight_uts   numeric(5,2) not null default 30,
  add column if not exists weight_uas   numeric(5,2) not null default 40;

alter table public.courses drop constraint if exists courses_weights_sum_chk;

alter table public.courses add constraint courses_weights_sum_chk
  check (
    weight_tugas >= 0 and weight_kuis >= 0 and weight_uts >= 0 and weight_uas >= 0
    and weight_tugas + weight_kuis + weight_uts + weight_uas = 100
  );
