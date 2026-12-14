-- ============================================================
-- Anti-Curang Tahap 1: Device Guard (1 HP = 1 Mahasiswa per Sesi)
--                      + Hadir Manual Ter-audit oleh Dosen
-- Jalankan di Supabase SQL Editor. Aman dijalankan berulang (idempotent).
-- ============================================================

-- 1. Kolom identifikasi perangkat & audit metode presensi di attendance_logs
alter table public.attendance_logs
  add column if not exists device_hash text,
  add column if not exists verification_method text not null default 'qr_dual_guard',
  add column if not exists manual_reason text,
  add column if not exists recorded_by uuid;

-- 2. Index unik parsial: 1 device_hash hanya boleh muncul 1x per session_id
--    (presensi manual memiliki device_hash = null sehingga tidak terhalang)
create unique index if not exists attendance_logs_session_device_unique
  on public.attendance_logs (session_id, device_hash)
  where device_hash is not null and device_hash <> '';

-- 3. Hapus signature lama 7-parameter agar tidak bentrok overload di PostgREST
drop function if exists public.record_attendance_secure(
  uuid, uuid, bigint, text, double precision, double precision, boolean
);

-- 4. Perbarui record_attendance_secure dengan Device Guard (p_device_hash)
create or replace function public.record_attendance_secure(
  p_session_id  uuid,
  p_student_id  uuid,
  p_time_block  bigint,
  p_token       text,
  p_lat         double precision default null,
  p_lng         double precision default null,
  p_is_mocked   boolean default false,
  p_device_hash text default null
)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_session      record;
  v_now_block    bigint := floor(extract(epoch from now()) / 30)::bigint;
  v_expected     text;
  v_a            double precision;
  v_distance     double precision := 0;
  v_require_geo  boolean := true;
  v_clean_device text := nullif(trim(coalesce(p_device_hash, '')), '');
  v_other_owner  uuid;
  v_result       json;
begin
  select * into v_session from public.class_sessions where id = p_session_id;
  if not found then
    return json_build_object('success', false, 'message', 'Sesi tidak ditemukan.');
  end if;

  if v_session.is_active is not true then
    return json_build_object('success', false, 'message', 'Sesi presensi sudah ditutup.');
  end if;

  -- Guard 1: QR dinamis (selalu wajib untuk Reguler maupun Event)
  if p_time_block is null or p_time_block not in (v_now_block, v_now_block - 1) then
    return json_build_object(
      'success', false,
      'message', 'QR kedaluwarsa. Pindai ulang QR terbaru dari layar dosen.'
    );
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
      return json_build_object(
        'success', false,
        'message', 'Terdeteksi lokasi palsu (Mock GPS). Presensi ditolak.'
      );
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
      return json_build_object(
        'success', false,
        'message', format(
          'Di luar radius kelas. Jarak Anda %s m, batas %s m (kurang %s m).',
          round(v_distance::numeric, 1),
          v_session.radius_meter,
          round((v_distance - v_session.radius_meter)::numeric, 1)
        )
      );
    end if;
  end if;

  -- Guard 3: Device Guard (1 perangkat fisik hanya boleh 1 mahasiswa per sesi)
  if v_clean_device is not null then
    select student_id
    into v_other_owner
    from public.attendance_logs
    where session_id = p_session_id
      and device_hash = v_clean_device
      and student_id <> p_student_id
    limit 1;

    if found then
      return json_build_object(
        'success', false,
        'code', 'device_already_used',
        'message', 'Presensi ditolak: Perangkat ini sudah digunakan untuk presensi mahasiswa lain pada sesi ini.'
      );
    end if;
  end if;

  v_result := public.record_attendance(
    p_session_id => p_session_id,
    p_student_id => p_student_id,
    p_distance   => round(v_distance::numeric, 1),
    p_is_mocked  => false
  );

  if coalesce((v_result->>'success')::boolean, false) then
    begin
      update public.attendance_logs
      set
        device_hash = v_clean_device,
        verification_method = case
          when v_require_geo then 'qr_dual_guard'
          else 'qr_event_free'
        end
      where session_id = p_session_id
        and student_id = p_student_id;
    exception
      when unique_violation then
        delete from public.attendance_logs
        where session_id = p_session_id
          and student_id = p_student_id
          and (device_hash is null or device_hash = '');
        return json_build_object(
          'success', false,
          'code', 'device_already_used',
          'message', 'Presensi ditolak: Perangkat ini sudah digunakan untuk presensi mahasiswa lain pada sesi ini.'
        );
    end;
  end if;

  return v_result;
end;
$$;

grant execute on function public.record_attendance_secure(
  uuid, uuid, bigint, text, double precision, double precision, boolean, text
) to anon, authenticated;

-- 5. RPC Presensi Manual Ter-audit oleh Dosen (khusus kondisi darurat saat sesi aktif)
create or replace function public.record_manual_attendance(
  p_session_id  uuid,
  p_student_id  uuid,
  p_lecturer_id uuid,
  p_reason      text
)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session      record;
  v_student_role text;
  v_clean_reason text := trim(coalesce(p_reason, ''));
begin
  if length(v_clean_reason) < 5 then
    return json_build_object(
      'success', false,
      'message', 'Alasan presensi manual wajib diisi minimal 5 karakter.'
    );
  end if;

  select * into v_session from public.class_sessions where id = p_session_id;
  if not found then
    return json_build_object('success', false, 'message', 'Sesi tidak ditemukan.');
  end if;

  if v_session.is_active is not true then
    return json_build_object(
      'success', false,
      'message', 'Presensi manual hanya bisa dicatat saat sesi masih aktif.'
    );
  end if;

  if v_session.lecturer_id is distinct from p_lecturer_id then
    return json_build_object(
      'success', false,
      'message', 'Hanya dosen pengampu sesi yang berhak mencatat presensi manual.'
    );
  end if;

  select role::text into v_student_role from public.profiles where id = p_student_id;
  if not found then
    return json_build_object('success', false, 'message', 'Akun mahasiswa tidak ditemukan.');
  end if;

  if lower(coalesce(v_student_role, '')) <> 'mahasiswa' then
    return json_build_object('success', false, 'message', 'Target akun bukan mahasiswa.');
  end if;

  if exists (
    select 1 from public.attendance_logs
    where session_id = p_session_id and student_id = p_student_id
  ) then
    return json_build_object(
      'success', false,
      'message', 'Mahasiswa sudah tercatat hadir pada sesi ini.'
    );
  end if;

  if lower(coalesce(v_session.session_type, 'reguler')) = 'reguler' then
    if not exists (
      select 1 from public.enrollments
      where course_id = v_session.course_id and student_id = p_student_id
    ) then
      return json_build_object(
        'success', false,
        'message', 'Mahasiswa tidak terdaftar sebagai peserta KRS mata kuliah ini.'
      );
    end if;
  end if;

  insert into public.attendance_logs (
    session_id,
    student_id,
    status,
    verified_distance,
    is_mocked,
    verification_method,
    manual_reason,
    recorded_by,
    scanned_at
  ) values (
    p_session_id,
    p_student_id,
    'Hadir',
    0,
    false,
    'manual',
    v_clean_reason,
    p_lecturer_id,
    now()
  );

  return json_build_object(
    'success', true,
    'message', 'Presensi manual berhasil dicatat dan masuk Log Audit.'
  );
end;
$$;

grant execute on function public.record_manual_attendance(uuid, uuid, uuid, text)
  to anon, authenticated;
