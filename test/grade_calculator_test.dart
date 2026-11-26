import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/features/grades/domain/entities/grade_entities.dart';

void main() {
  group('GradeCalculator', () {
    test('nilai akhir memakai bobot 20/10/30/40', () {
      final f = GradeCalculator.finalScore(tugas: 80, kuis: 70, uts: 60, uas: 90);
      // 80*0.2 + 70*0.1 + 60*0.3 + 90*0.4 = 77
      expect(f, closeTo(77.0, 0.0001));
    });

    test('nilai akhir null bila ada komponen yang belum diisi', () {
      expect(GradeCalculator.finalScore(tugas: 80, kuis: 70, uts: 60), isNull);
      expect(GradeCalculator.finalScore(), isNull);
    });

    test('batas nilai huruf', () {
      expect(GradeCalculator.letterFor(100), 'A');
      expect(GradeCalculator.letterFor(80), 'A');
      expect(GradeCalculator.letterFor(79.99), 'B');
      expect(GradeCalculator.letterFor(70), 'B');
      expect(GradeCalculator.letterFor(60), 'C');
      expect(GradeCalculator.letterFor(50), 'D');
      expect(GradeCalculator.letterFor(49.99), 'E');
      expect(GradeCalculator.letterFor(0), 'E');
    });

    test('sebaran huruf dihitung dari daftar nilai akhir', () {
      final d = GradeCalculator.distribution([95, 85, 72, 65, 55, 20, 81]);
      expect(d, {'A': 3, 'B': 1, 'C': 1, 'D': 1, 'E': 1});
    });
  });

  group('StudentGrade dan CourseGradeSheet', () {
    const lengkap = StudentGrade(
      studentId: '1', name: 'Ani', nim: '001',
      tugas: 100, kuis: 100, uts: 100, uas: 100,
    );
    const sebagian = StudentGrade(studentId: '2', name: 'Budi', nim: '002', tugas: 90);

    test('mahasiswa dengan komponen kurang tidak punya nilai akhir', () {
      expect(sebagian.isComplete, isFalse);
      expect(sebagian.finalScore, isNull);
      expect(sebagian.letter, isNull);
      expect(lengkap.isComplete, isTrue);
      expect(lengkap.letter, 'A');
    });

    test('ringkasan kelas hanya dari mahasiswa yang lengkap', () {
      const sheet = CourseGradeSheet(
        courseId: 'c', courseName: 'Matkul', students: [lengkap, sebagian],
      );
      expect(sheet.completeCount, 1);
      expect(sheet.averageFinal, closeTo(100, 0.0001));
      expect(sheet.distribution['A'], 1);
    });
  });
}
