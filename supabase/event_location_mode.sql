-- ============================================================
-- Mode Lokasi Fleksibel untuk Event (Workshop & Kuliah Tamu).
-- Jalankan SEKALI di Supabase SQL Editor (aman diulang).
--
-- Aturan:
--  1. Sesi 'reguler' SELALU wajib Dual-Guard (QR dinamis + GPS ruangan).
--  2. Event ('workshop' / 'kuliah_tamu') bawaannya tetap Dual-Guard
--     (require_geofence = true), tetapi dosen dapat memilih mode
--     "Bebas Jarak" (require_geofence = false) untuk acara luar kampus / online.
--  3. Pada mode Bebas Jarak, Guard 1 (QR dinamis 30 detik + HMAC-SHA256)
--     tetap wajib berlaku; hanya validasi jarak GPS yang dilewati.
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

alter table public.class_sessions
  add column if not exists require_geofence boolean not null default true;

-- Pastikan kolom target_lat / target_lng / radius_meter boleh kosong bila
-- suatu saat event bebas jarak dibuka pada matkul yang belum punya ruangan
alter table public.class_sessions
  alter column target_lat drop not null,
  alter column target_lng drop not null,
  alter column radius_meter drop not null;

-- Hapus overload lama agar tidak ambigu
drop function if exists public.open_class_session(uuid, uuid, text);
drop function if exists public.open_class_session(uuid, uuid, text, text);

create or replace function public.open_class_session(
  p_course_id uuid,
  p_lecturer_id uuid,
  p_session_type text default 'reguler',
  p_event_title text default null,
  p_require_geofence boolean default true
)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  v_course      record;
  v_room        record;
  v_existing    record;
  v_session     record;
  v_dow         int  := extract(isodow from (now() at time zone 'Asia/Jakarta'))::int;
  v_time        time := (now() at time zone 'Asia/Jakarta')::time;
  v_type        text := lower(coalesce(p_session_type, 'reguler'));
  v_title       text := nullif(trim(coalesce(p_event_title, '')), '');
  v_require_geo boolean := true;
  v_has_any     boolean;
  v_in_slot     boolean;
  v_slots       text;
  v_has_room    boolean := false;
begin
  select * into v_course from courses where id = p_course_id;
  if not found then
    return json_build_object('success', false, 'message', 'Mata kuliah tidak ditemukan.');
  end if;

  if v_course.lecturer_id is distinct from p_lecturer_id then
    return json_build_object('success', false, 'message', 'Anda bukan dosen pengampu mata kuliah ini.');
  end if;

  if v_type not in ('reguler', 'workshop', 'kuliah_tamu') then
    v_type := 'reguler';
  end if;

  -- Sesi reguler selalu wajib geofence; event mengikuti pilihan dosen
  if v_type = 'reguler' then
    v_require_geo := true;
  else
    v_require_geo := coalesce(p_require_geofence, true);
  end if;

  -- Sesi yang masih aktif selalu boleh dilanjutkan
  select * into v_existing
  from class_sessions
  where course_id = p_course_id and is_active = true
  order by created_at desc
  limit 1;

  if found then
    return json_build_object('success', true, 'session', to_jsonb(v_existing));
  end if;

  if v_type = 'reguler' then
    select exists(select 1 from course_schedules where course_id = p_course_id)
      into v_has_any;

    if not v_has_any then
      return json_build_object('success', false,
        'message', 'Jadwal mata kuliah belum diatur. Hubungi admin.');
    end if;

    select exists(
      select 1 from course_schedules s
      where s.course_id = p_course_id
        and s.day_of_week = v_dow
        and v_time >= (s.start_time - interval '15 minutes')
        and v_time <= s.end_time
    ) into v_in_slot;

    if not v_in_slot then
      select string_agg(
               format('%s %s-%s',
                      (array['Senin','Selasa','Rabu','Kamis','Jumat','Sabtu','Minggu'])[s.day_of_week],
                      to_char(s.start_time, 'HH24:MI'),
                      to_char(s.end_time, 'HH24:MI')),
               ', ' order by s.day_of_week, s.start_time)
        into v_slots
      from course_schedules s
      where s.course_id = p_course_id;

      return json_build_object('success', false,
        'message', 'Di luar jadwal kuliah. Sesi reguler hanya bisa dibuka pada ' || v_slots ||
                   ' (mulai 15 menit sebelum jam mulai).');
    end if;
  else
    if v_title is null then
      return json_build_object('success', false, 'message', 'Judul event wajib diisi.');
    end if;
  end if;

  -- Cek ruangan bila tersedia; wajib aktif jika require_geofence = true
  if v_course.room_id is not null then
    select * into v_room from rooms where id = v_course.room_id;
    v_has_room := found;
  end if;

  if v_require_geo then
    if not v_has_room then
      return json_build_object('success', false,
        'message', 'Mata kuliah belum memiliki ruangan. Hubungi admin.');
    end if;
    if v_room.is_active is not true then
      return json_build_object('success', false,
        'message', 'Ruangan ' || v_room.room_name || ' sedang dinonaktifkan.');
    end if;
  end if;

  insert into class_sessions
    (lecturer_id, course_id, course_code, course_name, room_id, room_name,
     session_type, event_title, require_geofence,
     target_lat, target_lng, radius_meter, is_active, started_at)
  values
    (p_lecturer_id, v_course.id, v_course.course_code, v_course.course_name,
     case when v_has_room then v_room.id else null end,
     case
       when not v_require_geo then 'Bebas Lokasi (Luar Kampus / Online)'
       when v_has_room then v_room.room_name
       else null
     end,
     v_type,
     case when v_type = 'reguler' then null else v_title end,
     v_require_geo,
     case when v_has_room then v_room.latitude else null end,
     case when v_has_room then v_room.longitude else null end,
     case when v_has_room then round(v_room.radius_meters)::int else 0 end,
     true, now())
  returning * into v_session;

  return json_build_object('success', true, 'session', to_jsonb(v_session));
end;
$$;

grant execute on function public.open_class_session(uuid, uuid, text, text, boolean)
  to anon, authenticated;

-- Perbarui record_attendance_secure agar menghormati require_geofence
create or replace function public.record_attendance_secure(
  p_session_id uuid,
  p_student_id uuid,
  p_time_block bigint,
  p_token      text,
  p_lat        double precision default null,
  p_lng        double precision default null,
  p_is_mocked  boolean default false
)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_session     record;
  v_now_block   bigint := floor(extract(epoch from now()) / 30)::bigint;
  v_expected    text;
  v_a           double precision;
  v_distance    double precision := 0;
  v_require_geo boolean := true;
begin
  select * into v_session from class_sessions where id = p_session_id;
  if not found then
    return json_build_object('success', false, 'message', 'Sesi tidak ditemukan.');
  end if;

  if v_session.is_active is not true then
    return json_build_object('success', false, 'message', 'Sesi presensi sudah ditutup.');
  end if;

  -- Guard 1: QR dinamis (selalu wajib untuk Reguler maupun Event)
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

  -- Guard 2: GPS (wajib untuk sesi reguler & event Dual-Guard; dilewati untuk event Bebas Jarak)
  v_require_geo := (lower(coalesce(v_session.session_type, 'reguler')) = 'reguler')
                   or coalesce(v_session.require_geofence, true);

  if v_require_geo then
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
  end if;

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
