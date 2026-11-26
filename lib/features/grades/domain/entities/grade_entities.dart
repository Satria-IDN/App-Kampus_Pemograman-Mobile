/// Aturan penilaian: bobot komponen dan skala huruf (satu tempat, mudah diganti).
class GradeCalculator {
  static const double weightTugas = 0.20;
  static const double weightKuis = 0.10;
  static const double weightUts = 0.30;
  static const double weightUas = 0.40;

  static const List<String> letters = ['A', 'B', 'C', 'D', 'E'];

  /// Nilai akhir berbobot. Null bila ada komponen yang belum diisi.
  static double? finalScore({double? tugas, double? kuis, double? uts, double? uas}) {
    if (tugas == null || kuis == null || uts == null || uas == null) return null;
    return tugas * weightTugas + kuis * weightKuis + uts * weightUts + uas * weightUas;
  }

  /// A >= 80, B >= 70, C >= 60, D >= 50, selebihnya E.
  static String letterFor(double score) {
    if (score >= 80) return 'A';
    if (score >= 70) return 'B';
    if (score >= 60) return 'C';
    if (score >= 50) return 'D';
    return 'E';
  }

  /// Menghitung sebaran huruf dari daftar nilai akhir.
  static Map<String, int> distribution(Iterable<double> finals) {
    final result = {for (final l in letters) l: 0};
    for (final f in finals) {
      final l = letterFor(f);
      result[l] = (result[l] ?? 0) + 1;
    }
    return result;
  }
}

/// Nilai seorang mahasiswa pada satu mata kuliah (dipakai dosen untuk input).
class StudentGrade {
  final String studentId;
  final String name;
  final String nim;
  final double? tugas;
  final double? kuis;
  final double? uts;
  final double? uas;

  const StudentGrade({
    required this.studentId,
    required this.name,
    required this.nim,
    this.tugas,
    this.kuis,
    this.uts,
    this.uas,
  });

  bool get isComplete => tugas != null && kuis != null && uts != null && uas != null;

  double? get finalScore =>
      GradeCalculator.finalScore(tugas: tugas, kuis: kuis, uts: uts, uas: uas);

  String? get letter {
    final f = finalScore;
    return f == null ? null : GradeCalculator.letterFor(f);
  }
}

/// Daftar nilai satu kelas beserta ringkasannya.
class CourseGradeSheet {
  final String courseId;
  final String courseName;
  final List<StudentGrade> students;

  const CourseGradeSheet({
    required this.courseId,
    required this.courseName,
    required this.students,
  });

  int get completeCount => students.where((s) => s.isComplete).length;

  Iterable<double> get _finals => students.map((s) => s.finalScore).whereType<double>();

  double? get averageFinal {
    final list = _finals.toList();
    if (list.isEmpty) return null;
    return list.reduce((a, b) => a + b) / list.length;
  }

  Map<String, int> get distribution => GradeCalculator.distribution(_finals);
}

/// Nilai milik mahasiswa untuk satu mata kuliah, beserta ringkasan kelas.
class MyCourseGrade {
  final String courseId;
  final String code;
  final String name;
  final int sks;
  final double? tugas;
  final double? kuis;
  final double? uts;
  final double? uas;
  final Map<String, int> classDistribution;
  final double? classAverage;
  final int classCompleteCount;

  const MyCourseGrade({
    required this.courseId,
    required this.code,
    required this.name,
    required this.sks,
    this.tugas,
    this.kuis,
    this.uts,
    this.uas,
    required this.classDistribution,
    this.classAverage,
    required this.classCompleteCount,
  });

  double? get finalScore =>
      GradeCalculator.finalScore(tugas: tugas, kuis: kuis, uts: uts, uas: uas);

  String? get letter {
    final f = finalScore;
    return f == null ? null : GradeCalculator.letterFor(f);
  }

  bool get hasAnyScore => tugas != null || kuis != null || uts != null || uas != null;
}
