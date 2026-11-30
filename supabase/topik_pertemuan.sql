-- ============================================================
-- Materi / topik pertemuan (berita acara), diisi dosen.
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
-- ============================================================

alter table public.class_sessions
  add column if not exists topic text;
