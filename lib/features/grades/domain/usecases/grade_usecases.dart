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

/// Aturan bisnis: bobot berjumlah tepat 100 dan tiap bobot 0 sampai 100.
class SaveGradeWeights {
  final GradeRepository _repo;
  const SaveGradeWeights(this._repo);

  Future<void> call(String courseId, GradeWeights weights) {
    final each = [weights.tugas, weights.kuis, weights.uts, weights.uas];
    if (each.any((w) => w < 0 || w > 100)) {
      throw 'Setiap bobot harus antara 0 dan 100.';
    }
    if ((weights.total - 100).abs() >= 0.001) {
      throw 'Total bobot harus 100% (sekarang ${weights.total.toStringAsFixed(1)}%).';
    }
    return _repo.saveWeights(courseId, weights);
  }
}
