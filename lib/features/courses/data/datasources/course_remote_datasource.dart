import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/course_model.dart';

class CourseRemoteDataSource {
  static const String _columns =
      'id, course_code, course_name, sks, '
      'rooms(id, room_name, building, latitude, longitude, radius_meters, is_active)';

  final SupabaseClient _db;
  CourseRemoteDataSource([SupabaseClient? db]) : _db = db ?? Supabase.instance.client;

  Future<List<CourseModel>> fetchLecturerCourses(String lecturerId) async {
    final rows = await _db
        .from('courses')
        .select(_columns)
        .eq('lecturer_id', lecturerId)
        .order('course_name');
    return rows.map<CourseModel>((r) => CourseModel.fromJson(r)).toList();
  }

  Future<List<CourseModel>> fetchAllCourses() async {
    final rows = await _db.from('courses').select(_columns).order('course_name');
    return rows.map<CourseModel>((r) => CourseModel.fromJson(r)).toList();
  }

  Future<void> assignRoom(String courseId, String? roomId) async {
    try {
      await _db.from('courses').update({'room_id': roomId}).eq('id', courseId);
    } on PostgrestException catch (e) {
      throw e.message;
    }
  }

  // --- Manajemen master matkul (admin) ---
  Future<List<Map<String, dynamic>>> fetchAdminCourses() async {
    final rows = await _db
        .from('courses')
        .select(
          'id, course_code, course_name, sks, '
          'profiles!courses_lecturer_id_fkey(name), '
          'rooms(id, room_name), '
          'course_schedules(day_of_week, start_time, end_time), '
          'enrollments(student_id)',
        )
        .order('course_code');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchLecturers() async {
    final rows = await _db
        .from('profiles')
        .select('id, identifier_id, name')
        .eq('role', 'dosen')
        .order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> createCourse({
    required String code,
    required String name,
    required int sks,
    required String lecturerId,
    String? roomId,
    required List<Map<String, dynamic>> schedules,
  }) async {
    try {
      final inserted = await _db
          .from('courses')
          .insert({
            'course_code': code,
            'course_name': name,
            'sks': sks,
            'lecturer_id': lecturerId,
            'room_id': ?roomId,
          })
          .select('id')
          .single();
      final courseId = inserted['id'] as String;

      if (schedules.isNotEmpty) {
        try {
          await _db.from('course_schedules').insert(
                schedules.map((s) => {...s, 'course_id': courseId}).toList(),
              );
        } on PostgrestException {
          // Batalkan matkul agar tidak tersisa data setengah jadi
          await _db.from('courses').delete().eq('id', courseId);
          rethrow;
        }
      }
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw 'Kode mata kuliah atau jadwal sudah ada.';
      throw e.message;
    }
  }

  Future<void> deleteCourse(String courseId) async {
    try {
      await _db.from('courses').delete().eq('id', courseId);
    } on PostgrestException catch (e) {
      throw e.message;
    }
  }

  // --- KRS: peserta mata kuliah & kunci KRS ---
  Future<List<Map<String, dynamic>>> fetchStudents() async {
    try {
      final rows = await _db
          .from('profiles')
          .select('id, identifier_id, name, krs_locked')
          .eq('role', 'mahasiswa')
          .order('name');
      return List<Map<String, dynamic>>.from(rows);
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.message.contains('krs_locked')) {
        final rows = await _db
            .from('profiles')
            .select('id, identifier_id, name')
            .eq('role', 'mahasiswa')
            .order('name');
        return List<Map<String, dynamic>>.from(rows);
      }
      rethrow;
    }
  }

  Future<Set<String>> fetchEnrolledStudentIds(String courseId) async {
    final rows = await _db
        .from('enrollments')
        .select('student_id')
        .eq('course_id', courseId);
    return rows.map<String>((r) => r['student_id'].toString()).toSet();
  }

  /// Menyamakan daftar peserta dengan [studentIds]: yang baru ditambah, yang dicabut dihapus.
  Future<void> setEnrollments(String courseId, Set<String> studentIds) async {
    try {
      final current = await fetchEnrolledStudentIds(courseId);
      final toAdd = studentIds.difference(current);
      final toRemove = current.difference(studentIds);

      if (toAdd.isNotEmpty) {
        await _db.from('enrollments').insert(
              toAdd.map((id) => {'student_id': id, 'course_id': courseId}).toList(),
            );
      }
      if (toRemove.isNotEmpty) {
        await _db
            .from('enrollments')
            .delete()
            .eq('course_id', courseId)
            .inFilter('student_id', toRemove.toList());
      }
    } on PostgrestException catch (e) {
      throw e.message;
    }
  }

  /// Admin membuka atau mengunci akses KRS satu atau banyak mahasiswa.
  Future<void> setStudentsKrsLock(List<String> studentIds, bool locked) async {
    if (studentIds.isEmpty) return;
    try {
      await _db
          .from('profiles')
          .update({'krs_locked': locked})
          .inFilter('id', studentIds);
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.message.contains('krs_locked')) {
        throw 'Kolom kunci KRS belum aktif. Jalankan SQL supabase/krs_lock.sql di Supabase SQL Editor.';
      }
      throw e.message;
    }
  }

  Future<bool> fetchStudentKrsLocked(String studentId) async {
    try {
      final row = await _db
          .from('profiles')
          .select('krs_locked')
          .eq('id', studentId)
          .maybeSingle();
      return row?['krs_locked'] == true;
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.message.contains('krs_locked')) {
        return false;
      }
      throw e.message;
    }
  }

  Future<Set<String>> fetchStudentEnrolledCourseIds(String studentId) async {
    final rows = await _db
        .from('enrollments')
        .select('course_id')
        .eq('student_id', studentId);
    return rows.map<String>((r) => r['course_id'].toString()).toSet();
  }

  /// Mahasiswa menyimpan KRS lalu server langsung mengunci KRS (`krs_locked = true`).
  Future<String> submitStudentKrs(String studentId, Set<String> courseIds) async {
    try {
      final res = await _db.rpc(
        'submit_student_krs',
        params: {
          'p_student_id': studentId,
          'p_course_ids': courseIds.toList(),
        },
      );
      if (res is Map) {
        final ok = res['success'] == true;
        final msg = (res['message'] ?? '').toString();
        if (!ok) {
          throw msg.isEmpty ? 'Gagal menyimpan KRS.' : msg;
        }
        return msg.isEmpty ? 'KRS tersimpan dan dikunci.' : msg;
      }
      return 'KRS tersimpan dan dikunci.';
    } on PostgrestException catch (e) {
      // Fallback kompatibel bila fungsi RPC lama masih memiliki error cast enum `user_role`
      if (e.code == '22P02' || e.message.contains('user_role')) {
        return _submitStudentKrsFallback(studentId, courseIds);
      }
      if (e.code == 'PGRST202' || e.code == '42883' || e.message.contains('submit_student_krs')) {
        throw 'Fitur KRS mandiri & kunci belum aktif di database. Jalankan SQL supabase/krs_lock.sql di Supabase SQL Editor.';
      }
      throw e.message;
    }
  }

  /// Fallback penyimpanan & penguncian KRS langsung ke tabel bila RPC belum diperbarui.
  Future<String> _submitStudentKrsFallback(String studentId, Set<String> courseIds) async {
    if (courseIds.isEmpty) {
      throw 'Pilih minimal 1 mata kuliah.';
    }

    final alreadyLocked = await fetchStudentKrsLocked(studentId);
    if (alreadyLocked) {
      throw 'KRS Anda sudah terkunci. Hubungi Admin untuk membuka kunci revisi KRS.';
    }

    final selectedRows = await _db
        .from('courses')
        .select('id, sks')
        .inFilter('id', courseIds.toList());

    final validIds = selectedRows.map<String>((r) => r['id'].toString()).toSet();
    final totalSks = selectedRows.fold<int>(
      0,
      (sum, r) => sum + ((r['sks'] as num?)?.toInt() ?? 0),
    );
    if (totalSks > 24) {
      throw 'Total SKS ($totalSks SKS) melebihi batas maksimal 24 SKS.';
    }

    final current = await fetchStudentEnrolledCourseIds(studentId);
    final toAdd = validIds.difference(current);
    final toRemove = current.difference(validIds);

    if (toRemove.isNotEmpty) {
      await _db
          .from('enrollments')
          .delete()
          .eq('student_id', studentId)
          .inFilter('course_id', toRemove.toList());
    }
    if (toAdd.isNotEmpty) {
      await _db.from('enrollments').insert(
            toAdd.map((cid) => {'student_id': studentId, 'course_id': cid}).toList(),
          );
    }

    await setStudentsKrsLock([studentId], true);
    return 'KRS tersimpan ($totalSks SKS) dan otomatis dikunci.';
  }

  /// Mengganti seluruh jadwal mingguan matkul. Jika penyimpanan gagal,
  /// jadwal lama dikembalikan agar tidak hilang.
  Future<void> replaceSchedules(String courseId, List<Map<String, dynamic>> schedules) async {
    try {
      final old = await _db
          .from('course_schedules')
          .select('day_of_week, start_time, end_time')
          .eq('course_id', courseId);

      await _db.from('course_schedules').delete().eq('course_id', courseId);

      if (schedules.isNotEmpty) {
        try {
          await _db.from('course_schedules').insert(
                schedules.map((s) => {...s, 'course_id': courseId}).toList(),
              );
        } on PostgrestException {
          if (old.isNotEmpty) {
            await _db.from('course_schedules').insert(
                  old.map((s) => {...s, 'course_id': courseId}).toList(),
                );
          }
          rethrow;
        }
      }
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw 'Ada jadwal ganda (hari dan jam mulai yang sama).';
      throw e.message;
    }
  }
}
