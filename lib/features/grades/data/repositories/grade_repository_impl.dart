import '../../domain/entities/grade_entities.dart';
import '../../domain/repositories/grade_repository.dart';
import '../datasources/grade_remote_datasource.dart';

class GradeRepositoryImpl implements GradeRepository {
  final GradeRemoteDataSource _remote;
  GradeRepositoryImpl([GradeRemoteDataSource? remote])
      : _remote = remote ?? GradeRemoteDataSource();

  static double? _num(dynamic v) => (v as num?)?.toDouble();

  @override
  Future<CourseGradeSheet> getCourseSheet(String courseId, String courseName) async {
    final enrolled = await _remote.fetchEnrolled(courseId);
    final grades = await _remote.fetchGrades(courseId);

    final byStudent = <String, Map<String, dynamic>>{
      for (final g in grades)
        if (g['student_id'] != null) g['student_id'].toString(): g,
    };

    final students = <StudentGrade>[];
    for (final row in enrolled) {
      final id = row['student_id']?.toString();
      if (id == null) continue;
      final profile = row['profiles'];
      final g = byStudent[id];
      students.add(StudentGrade(
        studentId: id,
        name: profile is Map<String, dynamic> ? (profile['name'] ?? 'Mahasiswa').toString() : 'Mahasiswa',
        nim: profile is Map<String, dynamic> ? (profile['identifier_id'] ?? '-').toString() : '-',
        tugas: g == null ? null : _num(g['tugas']),
        kuis: g == null ? null : _num(g['kuis']),
        uts: g == null ? null : _num(g['uts']),
        uas: g == null ? null : _num(g['uas']),
      ));
    }
    students.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return CourseGradeSheet(courseId: courseId, courseName: courseName, students: students);
  }

  @override
  Future<void> saveGrades(String courseId, List<StudentGrade> grades) {
    final now = DateTime.now().toUtc().toIso8601String();
    final rows = grades
        .map<Map<String, dynamic>>((g) => {
              'course_id': courseId,
              'student_id': g.studentId,
              'tugas': g.tugas,
              'kuis': g.kuis,
              'uts': g.uts,
              'uas': g.uas,
              'updated_at': now,
            })
        .toList();
    return _remote.upsertGrades(rows);
  }

  @override
  Future<List<MyCourseGrade>> getMyGrades(String studentId) async {
    final enrollRows = await _remote.fetchEnrollmentsWithCourses(studentId);
    final courses = <Map<String, dynamic>>[];
    for (final row in enrollRows) {
      final c = row['courses'];
      if (c is Map<String, dynamic>) courses.add(c);
    }
    final courseIds = courses.map((c) => c['id'] as String).toList();
    final allGrades = await _remote.fetchGradesForCourses(courseIds);

    final result = <MyCourseGrade>[];
    for (final c in courses) {
      final id = c['id'] as String;
      final inCourse = allGrades.where((g) => g['course_id'] == id).toList();

      // Ringkasan kelas hanya dari mahasiswa yang nilainya sudah lengkap
      final finals = <double>[];
      for (final g in inCourse) {
        final f = GradeCalculator.finalScore(
          tugas: _num(g['tugas']),
          kuis: _num(g['kuis']),
          uts: _num(g['uts']),
          uas: _num(g['uas']),
        );
        if (f != null) finals.add(f);
      }

      Map<String, dynamic>? mine;
      for (final g in inCourse) {
        if (g['student_id'] == studentId) mine = g;
      }

      result.add(MyCourseGrade(
        courseId: id,
        code: (c['course_code'] ?? '').toString(),
        name: (c['course_name'] ?? '').toString(),
        sks: (c['sks'] as num?)?.toInt() ?? 0,
        tugas: mine == null ? null : _num(mine['tugas']),
        kuis: mine == null ? null : _num(mine['kuis']),
        uts: mine == null ? null : _num(mine['uts']),
        uas: mine == null ? null : _num(mine['uas']),
        classDistribution: GradeCalculator.distribution(finals),
        classAverage: finals.isEmpty ? null : finals.reduce((a, b) => a + b) / finals.length,
        classCompleteCount: finals.length,
      ));
    }
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }
}
