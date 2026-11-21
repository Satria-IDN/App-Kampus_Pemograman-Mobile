-- ============================================================
-- Seed skenario demo "Bahaya Alpa" untuk SATU mata kuliah.
-- Ubah tiga nilai di bagian "params", lalu jalankan SEKALI.
--
-- Hasil: 3 pertemuan reguler yang sudah ditutup (7, 14, 21 hari lalu).
--  - nim_alpa2 hanya hadir di pertemuan terbaru  -> 2 alpa (kartu merah)
--  - nim_aman  hadir di ketiganya                -> 0 alpa
-- Syarat: mahasiswa sudah terdaftar di matkul itu (tab Matkul, ikon peserta).
-- Aturan sesi: sesi tertutup tanpa satu pun kehadiran TIDAK dihitung,
-- jadi tiap sesi seed ini punya satu kehadiran agar tetap terhitung.
--
-- Hapus kembali (khusus data seed ini):
--   delete from public.class_sessions where room_name = 'SEED-ALPA';
-- ============================================================

with params as (
  select 'IF403'::text       as course_code,   -- ganti dengan kode matkul demo
         '20240801248'::text as nim_alpa2,     -- NIM yang akan punya 2 alpa
         '20240801048'::text as nim_aman       -- NIM yang hadir di semua pertemuan
),
s as (
  insert into public.class_sessions
    (course_id, course_code, course_name, room_name, session_type,
     target_lat, target_lng, radius_meter, is_active, started_at, ended_at, lecturer_id)
  select c.id, c.course_code, c.course_name, 'SEED-ALPA', 'reguler',
         coalesce(r.latitude, 0), coalesce(r.longitude, 0), 50, false,
         now() - make_interval(days => n),
         now() - make_interval(days => n) + interval '2 hours',
         c.lecturer_id
  from params
  join public.courses c on c.course_code = params.course_code
  left join public.rooms r on r.id = c.room_id
  cross join generate_series(7, 21, 7) as n
  returning id, started_at
),
hadir_terakhir as (
  insert into public.attendance_logs
    (session_id, student_id, status, verified_distance, scanned_at)
  select s.id, p.id, 'Hadir', 12, s.started_at + interval '5 minutes'
  from s, params, public.profiles p
  where p.identifier_id = params.nim_alpa2
    and s.started_at = (select max(started_at) from s)
  returning 1
)
insert into public.attendance_logs
  (session_id, student_id, status, verified_distance, scanned_at)
select s.id, p.id, 'Hadir', 10, s.started_at + interval '5 minutes'
from s, params, public.profiles p
where p.identifier_id = params.nim_aman;
