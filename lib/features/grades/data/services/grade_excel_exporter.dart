import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/entities/grade_entities.dart';

/// Hasil ekspor file Excel (.xlsx).
class ExcelExportResult {
  final String fileName;
  final String filePath;

  const ExcelExportResult({
    required this.fileName,
    required this.filePath,
  });
}

/// Membuat dan mengekspor laporan nilai mata kuliah (Dosen) maupun hasil nilai
/// mahasiswa (KHS) menjadi file Excel (.xlsx).
class GradeExcelExporter {
  static const String _xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static final ExcelColor _headerBg = ExcelColor.fromHexString('FF4F46E5');
  static final ExcelColor _subHeaderBg = ExcelColor.fromHexString('FFEEF2FF');
  static final ExcelColor _zebraBg = ExcelColor.fromHexString('FFF8FAFC');
  static final ExcelColor _borderHex = ExcelColor.fromHexString('FFCBD5E1');
  static final ExcelColor _titleText = ExcelColor.fromHexString('FF1E293B');

  static Border get _thinBorder => Border(
        borderStyle: BorderStyle.Thin,
        borderColorHex: _borderHex,
      );

  static CellStyle get _titleStyle => CellStyle(
        bold: true,
        fontSize: 13,
        fontColorHex: _titleText,
      );

  static CellStyle get _metaLabelStyle => CellStyle(
        bold: true,
        fontSize: 10,
        fontColorHex: _titleText,
      );

  static CellStyle get _metaValueStyle => CellStyle(
        fontSize: 10,
        fontColorHex: _titleText,
      );

  static CellStyle get _tableHeaderStyle => CellStyle(
        bold: true,
        fontSize: 10,
        fontColorHex: ExcelColor.white,
        backgroundColorHex: _headerBg,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        leftBorder: _thinBorder,
        rightBorder: _thinBorder,
        topBorder: _thinBorder,
        bottomBorder: _thinBorder,
      );

  static CellStyle _dataStyle({
    bool zebra = false,
    bool bold = false,
    HorizontalAlign align = HorizontalAlign.Left,
    ExcelColor? bg,
  }) {
    return CellStyle(
      bold: bold,
      fontSize: 10,
      backgroundColorHex: bg ?? (zebra ? _zebraBg : ExcelColor.none),
      horizontalAlign: align,
      verticalAlign: VerticalAlign.Center,
      leftBorder: _thinBorder,
      rightBorder: _thinBorder,
      topBorder: _thinBorder,
      bottomBorder: _thinBorder,
    );
  }

  /// Membangun byte `.xlsx` laporan nilai seluruh peserta mata kuliah (Dosen).
  static Uint8List buildCourseGradeExcelBytes({
    required String courseCode,
    required CourseGradeSheet sheet,
    DateTime? exportedAt,
  }) {
    final now = exportedAt ?? DateTime.now();
    final excel = Excel.createExcel();
    const sheetName = 'Laporan Nilai';
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    if (defaultSheet != sheetName) {
      excel.rename(defaultSheet, sheetName);
    }
    final ws = excel[sheetName];

    final w = sheet.weights;

    // Judul & metadata (gabungkan kolom 0-1 untuk label agar tidak terpotong di Excel)
    ws.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 0),
    );
    _setCell(ws, 0, 0, TextCellValue('LAPORAN HASIL NILAI MATA KULIAH - CAMPUSPULSE'), _titleStyle);
    _setMetaRow(ws, 1, 'Mata Kuliah', '$courseCode - ${sheet.courseName}');
    _setMetaRow(
      ws,
      2,
      'Bobot Penilaian',
      'Tugas ${_fmtPct(w.tugas)}% | Kuis ${_fmtPct(w.kuis)}% | UTS ${_fmtPct(w.uts)}% | UAS ${_fmtPct(w.uas)}%',
    );
    _setMetaRow(ws, 3, 'Tanggal Ekspor', _formatTimestamp(now));

    // Header tabel (baris 5 / index 5)
    const headerRow = 5;
    final headers = <String>[
      'No',
      'NIM',
      'Nama Mahasiswa',
      'Tugas (${_fmtPct(w.tugas)}%)',
      'Kuis (${_fmtPct(w.kuis)}%)',
      'UTS (${_fmtPct(w.uts)}%)',
      'UAS (${_fmtPct(w.uas)}%)',
      'Nilai Akhir',
      'Huruf',
      'Status',
    ];
    for (var col = 0; col < headers.length; col++) {
      _setCell(ws, headerRow, col, TextCellValue(headers[col]), _tableHeaderStyle);
    }

    // Data mahasiswa
    var row = headerRow + 1;
    for (var i = 0; i < sheet.students.length; i++) {
      final s = sheet.students[i];
      final zebra = i.isOdd;
      final finalScore = s.finalScore;
      final letter = s.letter;
      final status = finalScore == null ? 'Belum Lengkap' : 'Lengkap';

      _setCell(ws, row, 0, IntCellValue(i + 1), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 1, TextCellValue(s.nim), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 2, TextCellValue(s.name), _dataStyle(zebra: zebra));
      _setCell(ws, row, 3, _scoreCell(s.tugas, enabled: w.tugas > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 4, _scoreCell(s.kuis, enabled: w.kuis > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 5, _scoreCell(s.uts, enabled: w.uts > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 6, _scoreCell(s.uas, enabled: w.uas > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(
        ws,
        row,
        7,
        finalScore == null ? TextCellValue('-') : DoubleCellValue(_round1(finalScore)),
        _dataStyle(zebra: zebra, bold: true, align: HorizontalAlign.Center),
      );
      _setCell(
        ws,
        row,
        8,
        TextCellValue(letter ?? '-'),
        _dataStyle(zebra: zebra, bold: true, align: HorizontalAlign.Center),
      );
      _setCell(ws, row, 9, TextCellValue(status), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      row++;
    }

    // Baris rata-rata komponen & ringkasan
    final compAvg = sheet.componentAverages;
    final avgRow = row;
    _setCell(ws, avgRow, 0, TextCellValue(''), _dataStyle(bg: _subHeaderBg));
    _setCell(ws, avgRow, 1, TextCellValue(''), _dataStyle(bg: _subHeaderBg));
    _setCell(ws, avgRow, 2, TextCellValue('Rata-rata Kelas'), _dataStyle(bg: _subHeaderBg, bold: true));
    _setCell(ws, avgRow, 3, _scoreCell(compAvg['Tugas'], enabled: w.tugas > 0), _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center));
    _setCell(ws, avgRow, 4, _scoreCell(compAvg['Kuis'], enabled: w.kuis > 0), _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center));
    _setCell(ws, avgRow, 5, _scoreCell(compAvg['UTS'], enabled: w.uts > 0), _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center));
    _setCell(ws, avgRow, 6, _scoreCell(compAvg['UAS'], enabled: w.uas > 0), _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center));
    _setCell(
      ws,
      avgRow,
      7,
      sheet.averageFinal == null ? TextCellValue('-') : DoubleCellValue(_round1(sheet.averageFinal!)),
      _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center),
    );
    _setCell(
      ws,
      avgRow,
      8,
      TextCellValue(sheet.averageFinal == null ? '-' : GradeCalculator.letterFor(sheet.averageFinal!)),
      _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center),
    );
    _setCell(
      ws,
      avgRow,
      9,
      TextCellValue('${sheet.completeCount}/${sheet.students.length} lengkap'),
      _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center),
    );

    final dist = sheet.distribution;
    final summaryRow = avgRow + 2;
    _setMetaRow(
      ws,
      summaryRow,
      'Sebaran Nilai',
      GradeCalculator.letters.map((l) => '$l: ${dist[l] ?? 0}').join('  |  '),
    );

    // Lebar kolom agar rapi langsung saat dibuka di Excel / Sheets
    final widths = [6.0, 16.0, 30.0, 14.0, 14.0, 14.0, 14.0, 13.0, 9.0, 16.0];
    for (var col = 0; col < widths.length; col++) {
      ws.setColumnWidth(col, widths[col]);
    }

    final encoded = excel.encode();
    if (encoded == null) {
      throw StateError('Gagal membuat file Excel.');
    }
    return Uint8List.fromList(encoded);
  }

  /// Membangun byte `.xlsx` laporan hasil nilai pribadi mahasiswa (KHS).
  static Uint8List buildStudentGradesExcelBytes({
    required String studentName,
    required String nim,
    String? ipk,
    String? totalSks,
    required List<MyCourseGrade> grades,
    DateTime? exportedAt,
  }) {
    final now = exportedAt ?? DateTime.now();
    final excel = Excel.createExcel();
    const sheetName = 'Hasil Nilai';
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    if (defaultSheet != sheetName) {
      excel.rename(defaultSheet, sheetName);
    }
    final ws = excel[sheetName];

    // Judul & metadata mahasiswa
    ws.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: 11, rowIndex: 0),
    );
    _setCell(ws, 0, 0, TextCellValue('LAPORAN HASIL NILAI MAHASISWA - CAMPUSPULSE'), _titleStyle);
    _setMetaRow(ws, 1, 'Nama Mahasiswa', studentName);
    _setMetaRow(ws, 2, 'NIM', nim);
    if ((ipk != null && ipk.isNotEmpty) || (totalSks != null && totalSks.isNotEmpty)) {
      _setMetaRow(ws, 3, 'IPK / Total SKS', '${ipk ?? '-'}  /  ${totalSks ?? '-'} SKS');
    }
    _setMetaRow(ws, 4, 'Tanggal Ekspor', _formatTimestamp(now));

    // Header tabel
    const headerRow = 6;
    const headers = <String>[
      'No',
      'Kode',
      'Mata Kuliah',
      'SKS',
      'Tugas',
      'Kuis',
      'UTS',
      'UAS',
      'Bobot (T/K/UTS/UAS)',
      'Nilai Akhir',
      'Huruf',
      'Rata-rata Kelas',
    ];
    for (var col = 0; col < headers.length; col++) {
      _setCell(ws, headerRow, col, TextCellValue(headers[col]), _tableHeaderStyle);
    }

    var row = headerRow + 1;
    var sumSks = 0;
    final completedFinals = <double>[];

    for (var i = 0; i < grades.length; i++) {
      final g = grades[i];
      final zebra = i.isOdd;
      final w = g.weights;
      final finalScore = g.finalScore;
      sumSks += g.sks;
      if (finalScore != null) completedFinals.add(finalScore);

      final weightText =
          '${_fmtPct(w.tugas)}/${_fmtPct(w.kuis)}/${_fmtPct(w.uts)}/${_fmtPct(w.uas)}%';

      _setCell(ws, row, 0, IntCellValue(i + 1), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 1, TextCellValue(g.code), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 2, TextCellValue(g.name), _dataStyle(zebra: zebra));
      _setCell(ws, row, 3, IntCellValue(g.sks), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 4, _scoreCell(g.tugas, enabled: w.tugas > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 5, _scoreCell(g.kuis, enabled: w.kuis > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 6, _scoreCell(g.uts, enabled: w.uts > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 7, _scoreCell(g.uas, enabled: w.uas > 0), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(ws, row, 8, TextCellValue(weightText), _dataStyle(zebra: zebra, align: HorizontalAlign.Center));
      _setCell(
        ws,
        row,
        9,
        finalScore == null ? TextCellValue('-') : DoubleCellValue(_round1(finalScore)),
        _dataStyle(zebra: zebra, bold: true, align: HorizontalAlign.Center),
      );
      _setCell(
        ws,
        row,
        10,
        TextCellValue(g.letter ?? '-'),
        _dataStyle(zebra: zebra, bold: true, align: HorizontalAlign.Center),
      );
      _setCell(
        ws,
        row,
        11,
        g.classAverage == null ? TextCellValue('-') : DoubleCellValue(_round1(g.classAverage!)),
        _dataStyle(zebra: zebra, align: HorizontalAlign.Center),
      );
      row++;
    }

    // Baris ringkasan total
    final avgFinal = completedFinals.isEmpty
        ? null
        : completedFinals.reduce((a, b) => a + b) / completedFinals.length;

    _setCell(ws, row, 0, TextCellValue(''), _dataStyle(bg: _subHeaderBg));
    _setCell(ws, row, 1, TextCellValue(''), _dataStyle(bg: _subHeaderBg));
    _setCell(
      ws,
      row,
      2,
      TextCellValue('Total (${grades.length} Mata Kuliah)'),
      _dataStyle(bg: _subHeaderBg, bold: true),
    );
    _setCell(ws, row, 3, IntCellValue(sumSks), _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center));
    for (var col = 4; col <= 8; col++) {
      _setCell(ws, row, col, TextCellValue(''), _dataStyle(bg: _subHeaderBg));
    }
    _setCell(
      ws,
      row,
      9,
      avgFinal == null ? TextCellValue('-') : DoubleCellValue(_round1(avgFinal)),
      _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center),
    );
    _setCell(
      ws,
      row,
      10,
      TextCellValue(avgFinal == null ? '-' : GradeCalculator.letterFor(avgFinal)),
      _dataStyle(bg: _subHeaderBg, bold: true, align: HorizontalAlign.Center),
    );
    _setCell(ws, row, 11, TextCellValue(''), _dataStyle(bg: _subHeaderBg));

    final widths = [6.0, 12.0, 32.0, 8.0, 10.0, 10.0, 10.0, 10.0, 20.0, 13.0, 9.0, 16.0];
    for (var col = 0; col < widths.length; col++) {
      ws.setColumnWidth(col, widths[col]);
    }

    final encoded = excel.encode();
    if (encoded == null) {
      throw StateError('Gagal membuat file Excel.');
    }
    return Uint8List.fromList(encoded);
  }

  /// Membuat file `.xlsx` laporan nilai mata kuliah lalu membuka dialog bagikan / simpan perangkat.
  static Future<ExcelExportResult> exportCourseGrades({
    required String courseCode,
    required CourseGradeSheet sheet,
    Rect? shareOrigin,
  }) async {
    final now = DateTime.now();
    final bytes = buildCourseGradeExcelBytes(
      courseCode: courseCode,
      sheet: sheet,
      exportedAt: now,
    );
    final safeCode = _sanitizeFilePart(courseCode);
    final safeName = _sanitizeFilePart(sheet.courseName);
    final fileName = 'Laporan_Nilai_${safeCode}_${safeName}_${_dateTag(now)}.xlsx';

    return _writeAndShare(
      bytes: bytes,
      fileName: fileName,
      subject: 'Laporan Nilai $courseCode - ${sheet.courseName}',
      text: 'Laporan hasil nilai mata kuliah $courseCode (${sheet.courseName}) dari CampusPulse.',
      shareOrigin: shareOrigin,
    );
  }

  /// Membuat file `.xlsx` hasil nilai mahasiswa lalu membuka dialog bagikan / simpan perangkat.
  static Future<ExcelExportResult> exportStudentGrades({
    required String studentName,
    required String nim,
    String? ipk,
    String? totalSks,
    required List<MyCourseGrade> grades,
    Rect? shareOrigin,
  }) async {
    final now = DateTime.now();
    final bytes = buildStudentGradesExcelBytes(
      studentName: studentName,
      nim: nim,
      ipk: ipk,
      totalSks: totalSks,
      grades: grades,
      exportedAt: now,
    );
    final safeNim = _sanitizeFilePart(nim);
    final fileName = 'Hasil_Nilai_${safeNim}_${_dateTag(now)}.xlsx';

    return _writeAndShare(
      bytes: bytes,
      fileName: fileName,
      subject: 'Hasil Nilai $studentName ($nim)',
      text: 'Laporan hasil nilai akademik $studentName (NIM $nim) dari CampusPulse.',
      shareOrigin: shareOrigin,
    );
  }

  static Future<ExcelExportResult> _writeAndShare({
    required Uint8List bytes,
    required String fileName,
    required String subject,
    required String text,
    Rect? shareOrigin,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: _xlsxMimeType,
            name: fileName,
          ),
        ],
        subject: subject,
        text: text,
        sharePositionOrigin: shareOrigin,
      ),
    );

    return ExcelExportResult(fileName: fileName, filePath: file.path);
  }

  static void _setMetaRow(Sheet ws, int row, String label, String value) {
    ws.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row),
      CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row),
    );
    _setCell(ws, row, 0, TextCellValue(label), _metaLabelStyle);
    _setCell(ws, row, 2, TextCellValue(value), _metaValueStyle);
  }

  static void _setCell(
    Sheet ws,
    int row,
    int col,
    CellValue value,
    CellStyle style,
  ) {
    final cell = ws.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row));
    cell.value = value;
    cell.cellStyle = style;
  }

  static CellValue _scoreCell(double? value, {required bool enabled}) {
    if (!enabled || value == null) return TextCellValue('-');
    return DoubleCellValue(_round2(value));
  }

  static double _round1(double v) => double.parse(v.toStringAsFixed(1));
  static double _round2(double v) => double.parse(v.toStringAsFixed(2));

  static String _fmtPct(double w) =>
      w == w.roundToDouble() ? w.toStringAsFixed(0) : w.toStringAsFixed(1);

  static String _formatTimestamp(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  static String _dateTag(DateTime dt) {
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  static String _sanitizeFilePart(String input) {
    final cleaned = input
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'CampusPulse';
    return cleaned.length > 32 ? cleaned.substring(0, 32) : cleaned;
  }
}
