-- ============================================================
-- Radius presensi bebas (revisi dosen): tidak lagi dibatasi 10/25/50 m.
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
-- Batas yang masuk akal 1 sampai 10.000 meter.
-- ============================================================

alter table public.rooms drop constraint if exists rooms_radius_chk;

alter table public.rooms add constraint rooms_radius_chk
  check (radius_meters >= 1 and radius_meters <= 10000);
