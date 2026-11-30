-- ============================================================
-- FR-15: Validasi presensi sepenuhnya di server.
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
--
-- Perubahan:
--  1. Kolom class_sessions.qr_secret: rahasia unik per sesi untuk token QR
--     HMAC-SHA256 (sebelumnya satu kunci tetap yang tertanam di aplikasi).
--  2. Fungsi record_attendance_secure: server memeriksa
--       - sesi masih aktif,
--       - blok waktu QR berlaku (blok sekarang atau 1 sebelumnya, jam server),
--       - token HMAC cocok,
--       - bukan Mock GPS,
--       - jarak Haversine dihitung SERVER dari koordinat mentah perangkat
--         dan harus di dalam radius ruangan sesi,
--     lalu meneruskan ke record_attendance (pemeriksaan KRS, presensi ganda,
--     dan penyimpanan tetap memakai fungsi yang sudah ada) dengan jarak
--     hasil hitungan server.
--
-- Aplikasi tetap berjalan bila file ini belum dijalankan (memakai token lama),
-- tetapi validasi server baru aktif setelah file ini dijalankan.
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

alter table public.class_sessions
  add column if not exists qr_secret text not null
  default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''));

create or replace function public.record_attendance_secure(
  p_session_id uuid,
  p_student_id uuid,
  p_time_block bigint,
  p_token      text,
  p_lat        double precision,
  p_lng        double precision,
  p_is_mocked  boolean default false
)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_session   record;
  v_now_block bigint := floor(extract(epoch from now()) / 30)::bigint;
  v_expected  text;
  v_a         double precision;
  v_distance  double precision;
begin
  select * into v_session from class_sessions where id = p_session_id;
  if not found then
    return json_build_object('success', false, 'message', 'Sesi tidak ditemukan.');
  end if;

  if v_session.is_active is not true then
    return json_build_object('success', false, 'message', 'Sesi presensi sudah ditutup.');
  end if;

  -- Guard 1: QR dinamis (blok 30 detik, toleransi satu blok sebelumnya)
  if p_time_block is null or p_time_block not in (v_now_block, v_now_block - 1) then
    return json_build_object('success', false,
      'message', 'QR kedaluwarsa. Pindai ulang QR terbaru dari layar dosen.');
  end if;

  v_expected := left(
    encode(
      hmac(
        convert_to(p_session_id::text || '-' || p_time_block::text, 'UTF8'),
        convert_to(v_session.qr_secret, 'UTF8'),
        'sha256'
      ),
      'hex'
    ),
    12
  );

  if p_token is distinct from v_expected then
    return json_build_object('success', false, 'message', 'QR tidak valid.');
  end if;

  -- Guard 2: GPS
  if coalesce(p_is_mocked, false) then
    return json_build_object('success', false,
      'message', 'Terdeteksi lokasi palsu (Mock GPS). Presensi ditolak.');
  end if;

  if p_lat is null or p_lng is null
     or v_session.target_lat is null or v_session.target_lng is null then
    return json_build_object('success', false, 'message', 'Data lokasi tidak lengkap.');
  end if;

  -- Haversine (jari-jari bumi rata-rata 6.371.000 m)
  v_a := power(sin(radians(p_lat - v_session.target_lat) / 2), 2)
       + cos(radians(v_session.target_lat)) * cos(radians(p_lat))
         * power(sin(radians(p_lng - v_session.target_lng) / 2), 2);
  v_distance := 2 * 6371000 * asin(least(1, sqrt(v_a)));

  if v_distance > v_session.radius_meter then
    return json_build_object('success', false,
      'message', format('Di luar radius kelas. Jarak Anda %s m, batas %s m (kurang %s m).',
                        round(v_distance::numeric, 1),
                        v_session.radius_meter,
                        round((v_distance - v_session.radius_meter)::numeric, 1)));
  end if;

  -- Pemeriksaan KRS, presensi ganda, dan penyimpanan oleh fungsi yang sudah ada,
  -- dengan jarak hasil hitungan server.
  return public.record_attendance(
    p_session_id => p_session_id,
    p_student_id => p_student_id,
    p_distance   => round(v_distance::numeric, 1),
    p_is_mocked  => false
  );
end;
$$;

grant execute on function public.record_attendance_secure(uuid, uuid, bigint, text, double precision, double precision, boolean)
  to anon, authenticated;

-- Opsional setelah semua perangkat memakai versi aplikasi terbaru: cabut akses
-- langsung ke fungsi lama agar presensi hanya bisa lewat record_attendance_secure
-- (sesuaikan tipe parameter dengan definisi record_attendance Anda).
-- revoke execute on function public.record_attendance(uuid, uuid, numeric, boolean) from anon, authenticated;
