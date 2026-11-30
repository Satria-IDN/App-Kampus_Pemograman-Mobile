import 'package:supabase_flutter/supabase_flutter.dart';

class GradeRemoteDataSource {
  final SupabaseClient _db;
  GradeRemoteDataSource([SupabaseClient? db]) : _db = db ?? Supabase.instance.client;

  Future<List<Map<String, dynamic>>> fetchEnrolled(String courseId) async {
    final rows = await _db
        .from('enrollments')
        .select('student_id, profiles(name, identifier_id)')
        .eq('course_id', courseId);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchGrades(String courseId) async {
    final rows = await _db
        .from('course_grades')
        .select('student_id, tugas, kuis, uts, uas')
        .eq('course_id', courseId);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> upsertGrades(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    try {
      await _db.from('course_grades').upsert(rows, onConflict: 'course_id,student_id');
    } on PostgrestException catch (e) {
      throw e.message;
    }
  }

  Future<List<Map<String, dynamic>>> fetchEnrollmentsWithCourses(String studentId) async {
    final rows = await _db
        .from('enrollments')
        .select('courses(id, course_code, course_name, sks)')
        .eq('student_id', studentId);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchGradesForCourses(List<String> courseIds) async {
    if (courseIds.isEmpty) return [];
    final rows = await _db
        .from('course_grades')
        .select('course_id, student_id, tugas, kuis, uts, uas')
        .inFilter('course_id', courseIds);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Bobot per mata kuliah. Bila kolom bobot belum ada di database, hasilnya kosong
  /// sehingga aplikasi memakai bobot bawaan.
  Future<List<Map<String, dynamic>>> fetchWeights(List<String> courseIds) async {
    if (courseIds.isEmpty) return [];
    try {
      final rows = await _db
          .from('courses')
          .select('id, weight_tugas, weight_kuis, weight_uts, weight_uas')
          .inFilter('id', courseIds);
      return List<Map<String, dynamic>>.from(rows);
    } on PostgrestException {
      return [];
    }
  }

  Future<void> updateWeights(String courseId, Map<String, dynamic> weights) async {
    try {
      await _db.from('courses').update(weights).eq('id', courseId);
    } on PostgrestException catch (e) {
      throw 'Gagal menyimpan bobot: ${e.message}. Pastikan SQL bobot_nilai.sql sudah dijalankan.';
    }
  }
}
