-- ============================================================
-- Nilai mahasiswa per mata kuliah (revisi dosen).
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
--
-- Komponen: tugas, kuis, uts, uas (0-100). Kosong (NULL) = belum dinilai.
-- Bobot dan skala huruf dihitung di aplikasi (GradeCalculator).
-- ============================================================

create table if not exists public.course_grades (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  tugas numeric(5,2) check (tugas is null or (tugas >= 0 and tugas <= 100)),
  kuis  numeric(5,2) check (kuis  is null or (kuis  >= 0 and kuis  <= 100)),
  uts   numeric(5,2) check (uts   is null or (uts   >= 0 and uts   <= 100)),
  uas   numeric(5,2) check (uas   is null or (uas   >= 0 and uas   <= 100)),
  updated_at timestamptz not null default now(),
  unique (course_id, student_id)
);

create index if not exists course_grades_course_idx
  on public.course_grades (course_id);
