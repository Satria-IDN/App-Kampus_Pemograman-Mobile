import '../entities/grade_entities.dart';
import '../repositories/grade_repository.dart';

class GetCourseGradeSheet {
  final GradeRepository _repo;
  const GetCourseGradeSheet(this._repo);

  Future<CourseGradeSheet> call(String courseId, String courseName) =>
      _repo.getCourseSheet(courseId, courseName);
}

/// Aturan bisnis: setiap komponen yang diisi harus 0 sampai 100.
class SaveGrades {
  final GradeRepository _repo;
  const SaveGrades(this._repo);

  Future<void> call(String courseId, List<StudentGrade> grades) {
    for (final g in grades) {
      for (final v in [g.tugas, g.kuis, g.uts, g.uas]) {
        if (v != null && (v < 0 || v > 100)) {
          throw 'Nilai ${g.name} harus antara 0 dan 100.';
        }
      }
    }
    return _repo.saveGrades(courseId, grades);
  }
}

class GetMyGrades {
  final GradeRepository _repo;
  const GetMyGrades(this._repo);

  Future<List<MyCourseGrade>> call(String studentId) => _repo.getMyGrades(studentId);
}
