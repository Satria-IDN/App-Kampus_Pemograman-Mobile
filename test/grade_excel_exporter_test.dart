import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/features/grades/data/services/grade_excel_exporter.dart';
import 'package:tugas_akhir/features/grades/domain/entities/grade_entities.dart';

void main() {
  group('GradeExcelExporter', () {
    test('membangun file Excel laporan nilai mata kuliah (Dosen) dengan benar', () {
      const weights = GradeWeights(tugas: 20, kuis: 10, uts: 30, uas: 40);
      const sheet = CourseGradeSheet(
        courseId: 'c1',
        courseName: 'Pemrograman Perangkat Bergerak',
        weights: weights,
        students: [
          StudentGrade(
            studentId: 's1',
            name: 'Satria Wijaya',
            nim: '20240801048',
            tugas: 90,
            kuis: 85,
            uts: 80,
            uas: 88,
            weights: weights,
          ),
          StudentGrade(
            studentId: 's2',
            name: 'Farizzi Rafli Hakim',
            nim: '20240801248',
            tugas: 75,
            kuis: null,
            uts: 70,
            uas: null,
            weights: weights,
          ),
        ],
      );

      final bytes = GradeExcelExporter.buildCourseGradeExcelBytes(
        courseCode: 'IF401',
        sheet: sheet,
        exportedAt: DateTime(2026, 12, 9, 10, 30),
      );

      expect(bytes, isNotEmpty);
      final decoded = Excel.decodeBytes(bytes);
      expect(decoded.tables.keys, contains('Laporan Nilai'));

      final ws = decoded.tables['Laporan Nilai']!;
      // Metadata & header
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 1)).value.toString(),
          contains('IF401'));
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 5)).value.toString(),
          'Nama Mahasiswa');

      // Baris mahasiswa pertama (row 6): 90*0.2 + 85*0.1 + 80*0.3 + 88*0.4 = 85.7 -> A
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 6)).value.toString(),
          '20240801048');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 6)).value.toString(),
          'Satria Wijaya');
      final finalVal = ws.cell(CellIndex.indexByColumnRow(columnIndex: 7, rowIndex: 6)).value;
      expect(finalVal, isA<DoubleCellValue>());
      expect((finalVal as DoubleCellValue).value, closeTo(85.7, 0.01));
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: 6)).value.toString(), 'A');

      // Baris mahasiswa kedua (row 7): belum lengkap
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 7, rowIndex: 7)).value.toString(), '-');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 7)).value.toString(),
          'Belum Lengkap');

      // Baris rata-rata kelas (row 8)
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 8)).value.toString(),
          'Rata-rata Kelas');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 8)).value.toString(),
          '1/2 lengkap');
    });

    test('membangun file Excel hasil nilai mahasiswa (KHS) dengan benar', () {
      const grades = [
        MyCourseGrade(
          courseId: 'c1',
          code: 'IF401',
          name: 'Pemrograman Perangkat Bergerak',
          sks: 3,
          tugas: 90,
          kuis: 85,
          uts: 80,
          uas: 88,
          classDistribution: {'A': 2, 'B': 0, 'C': 0, 'D': 0, 'E': 0},
          classAverage: 84.5,
          classCompleteCount: 2,
        ),
        MyCourseGrade(
          courseId: 'c2',
          code: 'IF402',
          name: 'Rekayasa Perangkat Lunak',
          sks: 3,
          tugas: 75,
          kuis: 70,
          uts: 72,
          uas: 78,
          classDistribution: {'A': 0, 'B': 2, 'C': 0, 'D': 0, 'E': 0},
          classAverage: 74.0,
          classCompleteCount: 2,
        ),
      ];

      final bytes = GradeExcelExporter.buildStudentGradesExcelBytes(
        studentName: 'Satria Wijaya',
        nim: '20240801048',
        ipk: '3.85',
        totalSks: '86',
        grades: grades,
        exportedAt: DateTime(2026, 12, 9, 10, 30),
      );

      expect(bytes, isNotEmpty);
      final decoded = Excel.decodeBytes(bytes);
      expect(decoded.tables.keys, contains('Hasil Nilai'));

      final ws = decoded.tables['Hasil Nilai']!;
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 1)).value.toString(),
          'Satria Wijaya');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 2)).value.toString(),
          '20240801048');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 7)).value.toString(),
          'IF401');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 10, rowIndex: 7)).value.toString(),
          'A');
      expect(ws.cell(CellIndex.indexByColumnRow(columnIndex: 10, rowIndex: 8)).value.toString(),
          'B');
      // Baris total (row 9): total SKS = 6
      final totalSksVal = ws.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 9)).value;
      expect(totalSksVal, isA<IntCellValue>());
      expect((totalSksVal as IntCellValue).value, 6);
    });
  });
}
