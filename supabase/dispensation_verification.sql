-- ============================================================
-- Verifikasi Otomatis & Hasil OCR Lampiran Dispensasi (CampusPulse)
-- Jalankan di Supabase SQL Editor. Aman dijalankan berulang (idempotent).
-- ============================================================

alter table public.dispensations
  add column if not exists ocr_text text,
  add column if not exists ocr_summary text,
  add column if not exists ocr_passed boolean,
  add column if not exists system_score integer;
