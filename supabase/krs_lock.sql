-- ============================================================
-- KRS Mandiri + Kunci KRS Mahasiswa (CampusPulse)
-- Jalankan di Supabase SQL Editor. Aman dijalankan berulang (idempotent).
-- ============================================================

-- 1. Kolom status kunci KRS per mahasiswa di tabel profiles.
--    false = mahasiswa boleh memilih/mengubah mata kuliah (KRS)
--    true  = KRS terkunci (hanya Admin yang dapat membuka kunci kembali)
alter table public.profiles
  add column if not exists krs_locked boolean not null default false;

-- 2. RPC untuk mahasiswa menyimpan KRS lalu otomatis mengunci KRS di server.
--    Validasi dilakukan di server agar mahasiswa yang sudah terkunci tidak
--    dapat mengubah KRS sendiri meskipun mencoba memanggil API langsung.
create or replace function public.submit_student_krs(
  p_student_id uuid,
  p_course_ids uuid[]
)
returns json
language plpgsql
security definer
as $$
declare
  v_profile    record;
  v_course_ids uuid[] := coalesce(p_course_ids, array[]::uuid[]);
  v_total_sks  integer := 0;
begin
  select id, role, coalesce(krs_locked, false) as krs_locked
  into v_profile
  from public.profiles
  where id = p_student_id;

  if not found then
    return json_build_object('success', false, 'message', 'Akun mahasiswa tidak ditemukan.');
  end if;

  if lower(coalesce(v_profile.role::text, '')) <> 'mahasiswa' then
    return json_build_object('success', false, 'message', 'Fitur KRS mandiri hanya untuk mahasiswa.');
  end if;

  if v_profile.krs_locked then
    return json_build_object(
      'success', false,
      'message', 'KRS Anda sudah terkunci. Hubungi Admin untuk membuka kunci revisi KRS.'
    );
  end if;

  if coalesce(array_length(v_course_ids, 1), 0) = 0 then
    return json_build_object('success', false, 'message', 'Pilih minimal 1 mata kuliah.');
  end if;

  select coalesce(sum(sks), 0)
  into v_total_sks
  from public.courses
  where id = any(v_course_ids);

  if v_total_sks > 24 then
    return json_build_object(
      'success', false,
      'message', format('Total SKS (%s SKS) melebihi batas maksimal 24 SKS.', v_total_sks)
    );
  end if;

  -- Hapus matkul yang tidak lagi dipilih
  delete from public.enrollments
  where student_id = p_student_id
    and not (course_id = any(v_course_ids));

  -- Tambahkan matkul baru yang dipilih
  insert into public.enrollments (student_id, course_id)
  select p_student_id, c.id
  from public.courses c
  where c.id = any(v_course_ids)
    and not exists (
      select 1
      from public.enrollments e
      where e.student_id = p_student_id
        and e.course_id = c.id
    );

  -- Kunci KRS mahasiswa secara otomatis (hanya Admin yang bisa membuka kunci)
  update public.profiles
  set krs_locked = true
  where id = p_student_id;

  return json_build_object(
    'success', true,
    'message', format('KRS tersimpan (%s SKS) dan otomatis dikunci.', v_total_sks),
    'total_sks', v_total_sks,
    'krs_locked', true
  );
end;
$$;

grant execute on function public.submit_student_krs(uuid, uuid[])
  to anon, authenticated;
