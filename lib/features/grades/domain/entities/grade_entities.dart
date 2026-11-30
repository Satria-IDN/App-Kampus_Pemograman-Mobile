/// Bobot komponen nilai dalam persen. Ditentukan dosen per mata kuliah dan
/// harus berjumlah 100. Komponen berbobot 0 tidak wajib diisi.
class GradeWeights {
  final double tugas;
  final double kuis;
  final double uts;
  final double uas;

  const GradeWeights({
    required this.tugas,
    required this.kuis,
    required this.uts,
    required this.uas,
  });

  /// Bobot bawaan bila dosen belum menentukannya.
  static const GradeWeights defaults = GradeWeights(tugas: 20, kuis: 10, uts: 30, uas: 40);

  double get total => tugas + kuis + uts + uas;

  bool get isValid {
    final each = [tugas, kuis, uts, uas];
    return (total - 100).abs() < 0.001 && each.every((w) => w >= 0 && w <= 100);
  }
}

/// Aturan penilaian: perhitungan nilai akhir dan skala huruf.
class GradeCalculator {
  static const List<String> letters = ['A', 'B', 'C', 'D', 'E'];

  /// Nilai akhir berbobot. Null bila ada komponen berbobot > 0 yang belum diisi.
  static double? finalScore({
    double? tugas,
    double? kuis,
    double? uts,
    double? uas,
    GradeWeights weights = GradeWeights.defaults,
  }) {
    final parts = <(double?, double)>[
      (tugas, weights.tugas),
      (kuis, weights.kuis),
      (uts, weights.uts),
      (uas, weights.uas),
    ];

    var sum = 0.0;
    for (final (score, weight) in parts) {
      if (weight <= 0) continue; // komponen tidak dipakai
      if (score == null) return null;
      sum += score * weight / 100;
    }
    return sum;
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
  final GradeWeights weights;

  const StudentGrade({
    required this.studentId,
    required this.name,
    required this.nim,
    this.tugas,
    this.kuis,
    this.uts,
    this.uas,
    this.weights = GradeWeights.defaults,
  });

  /// Lengkap bila semua komponen yang berbobot sudah diisi.
  bool get isComplete => finalScore != null;

  double? get finalScore => GradeCalculator.finalScore(
        tugas: tugas,
        kuis: kuis,
        uts: uts,
        uas: uas,
        weights: weights,
      );

  String? get letter {
    final f = finalScore;
    return f == null ? null : GradeCalculator.letterFor(f);
  }
}

/// Daftar nilai satu kelas beserta ringkasannya.
class CourseGradeSheet {
  final String courseId;
  final String courseName;
  final GradeWeights weights;
  final List<StudentGrade> students;

  const CourseGradeSheet({
    required this.courseId,
    required this.courseName,
    this.weights = GradeWeights.defaults,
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

  /// Rata-rata tiap komponen (hanya dari nilai yang sudah diisi).
  Map<String, double?> get componentAverages {
    double? avg(Iterable<double?> values) {
      final list = values.whereType<double>().toList();
      return list.isEmpty ? null : list.reduce((a, b) => a + b) / list.length;
    }

    return {
      'Tugas': avg(students.map((s) => s.tugas)),
      'Kuis': avg(students.map((s) => s.kuis)),
      'UTS': avg(students.map((s) => s.uts)),
      'UAS': avg(students.map((s) => s.uas)),
    };
  }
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
  final GradeWeights weights;
  final Map<String, int> classDistribution;
  final double? classAverage;
  final int classCompleteCount;
  final Map<String, double?> classComponentAverages; // rata-rata kelas per komponen

  const MyCourseGrade({
    required this.courseId,
    required this.code,
    required this.name,
    required this.sks,
    this.tugas,
    this.kuis,
    this.uts,
    this.uas,
    this.weights = GradeWeights.defaults,
    required this.classDistribution,
    this.classAverage,
    required this.classCompleteCount,
    this.classComponentAverages = const {},
  });

  double? get finalScore => GradeCalculator.finalScore(
        tugas: tugas,
        kuis: kuis,
        uts: uts,
        uas: uas,
        weights: weights,
      );

  String? get letter {
    final f = finalScore;
    return f == null ? null : GradeCalculator.letterFor(f);
  }

  bool get hasAnyScore => tugas != null || kuis != null || uts != null || uas != null;
}
