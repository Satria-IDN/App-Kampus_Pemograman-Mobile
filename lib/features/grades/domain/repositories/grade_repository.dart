import '../entities/grade_entities.dart';

abstract class GradeRepository {
  /// Daftar nilai seluruh peserta (KRS) sebuah mata kuliah.
  Future<CourseGradeSheet> getCourseSheet(String courseId, String courseName);

  /// Menyimpan nilai seluruh peserta sekaligus.
  Future<void> saveGrades(String courseId, List<StudentGrade> grades);

  /// Nilai milik seorang mahasiswa di semua matkul yang diambil.
  Future<List<MyCourseGrade>> getMyGrades(String studentId);
}
