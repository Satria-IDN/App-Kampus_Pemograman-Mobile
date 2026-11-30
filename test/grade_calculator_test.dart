import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/features/grades/domain/entities/grade_entities.dart';

void main() {
  group('GradeWeights', () {
    test('bobot bawaan 20/10/30/40 berjumlah 100 dan valid', () {
      expect(GradeWeights.defaults.total, closeTo(100, 0.0001));
      expect(GradeWeights.defaults.isValid, isTrue);
    });

    test('bobot tidak valid bila total bukan 100 atau ada yang negatif', () {
      expect(const GradeWeights(tugas: 20, kuis: 20, uts: 30, uas: 40).isValid, isFalse);
      expect(const GradeWeights(tugas: -10, kuis: 30, uts: 40, uas: 40).isValid, isFalse);
      expect(const GradeWeights(tugas: 0, kuis: 0, uts: 40, uas: 60).isValid, isTrue);
    });
  });

  group('GradeCalculator', () {
    test('nilai akhir memakai bobot bawaan 20/10/30/40', () {
      final f = GradeCalculator.finalScore(tugas: 80, kuis: 70, uts: 60, uas: 90);
      // 80*0.2 + 70*0.1 + 60*0.3 + 90*0.4 = 77
      expect(f, closeTo(77.0, 0.0001));
    });

    test('nilai akhir mengikuti bobot yang ditentukan dosen', () {
      const w = GradeWeights(tugas: 10, kuis: 10, uts: 40, uas: 40);
      final f = GradeCalculator.finalScore(tugas: 80, kuis: 70, uts: 60, uas: 90, weights: w);
      // 8 + 7 + 24 + 36 = 75
      expect(f, closeTo(75.0, 0.0001));
    });

    test('komponen berbobot 0 tidak wajib diisi', () {
      const w = GradeWeights(tugas: 0, kuis: 0, uts: 40, uas: 60);
      final f = GradeCalculator.finalScore(uts: 50, uas: 100, weights: w);
      // 20 + 60 = 80
      expect(f, closeTo(80.0, 0.0001));
    });

    test('nilai akhir null bila komponen berbobot belum diisi', () {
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
      expect(sheet.componentAverages['Tugas'], closeTo(95, 0.0001));
      expect(sheet.componentAverages['Kuis'], closeTo(100, 0.0001));
    });
  });
}
