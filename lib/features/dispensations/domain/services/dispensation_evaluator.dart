import '../entities/dispensation_entity.dart';

/// Hasil analisis teks OCR pada lampiran foto surat izin / sakit.
class OcrAnalysisResult {
  final bool hasReadableText;
  final List<String> matchedKeywords;
  final bool identityMatched;
  final bool passed;
  final String summary;
  final String truncatedText;

  const OcrAnalysisResult({
    required this.hasReadableText,
    required this.matchedKeywords,
    required this.identityMatched,
    required this.passed,
    required this.summary,
    required this.truncatedText,
  });
}

/// Satu indikator kelayakan pengajuan dispensasi.
class DispensationCheckItem {
  final String label;
  final bool passed;
  final String detail;

  const DispensationCheckItem({
    required this.label,
    required this.passed,
    required this.detail,
  });
}

/// Hasil evaluasi aturan bisnis + OCR untuk membantu keputusan ACC dosen.
class DispensationEvaluation {
  final bool recommendedApprove;
  final int score; // 0..100
  final List<DispensationCheckItem> checks;
  final List<String> warnings;

  const DispensationEvaluation({
    required this.recommendedApprove,
    required this.score,
    required this.checks,
    required this.warnings,
  });
}

/// Helper aturan bisnis murni untuk menganalisis hasil OCR lampiran dan menilai
/// kelayakan pengajuan dispensasi sebelum dosen memutuskan ACC / Tolak.
class DispensationEvaluator {
  static const int maxLateDays = 3;
  static const int maxEarlyDays = 14;
  static const int maxApprovedBeforeFlag = 2;
  static const int minClearReasonLength = 12;

  static const List<String> _sickKeywords = [
    'dokter',
    'dr.',
    'klinik',
    'rumah sakit',
    'rsud',
    'puskesmas',
    'medis',
    'kesehatan',
    'istirahat',
    'sakit',
    'diagnosa',
    'diagnosis',
    'resep',
    'pasien',
    'rawat',
    'surat keterangan',
    'pemeriksaan',
    'apotek',
    'bidan',
    'perawat',
  ];

  static const List<String> _permissionKeywords = [
    'surat',
    'izin',
    'ijin',
    'keterangan',
    'permohonan',
    'mengetahui',
    'hormat',
    'orang tua',
    'wali',
    'keluarga',
    'tugas',
    'kegiatan',
    'lomba',
    'instansi',
    'panitia',
    'undangan',
    'dinas',
    'organisasi',
    'acara',
    'dispensasi',
    'universitas',
    'fakultas',
    'keperluan',
  ];

  /// Menganalisis teks mentah hasil OCR dari lampiran foto surat.
  static OcrAnalysisResult analyzeOcrText({
    required String rawText,
    required String type,
    String? studentName,
    String? studentNim,
  }) {
    final cleaned = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = cleaned.toLowerCase();
    final words = lower.isEmpty
        ? const <String>[]
        : lower.split(' ').where((w) => w.isNotEmpty).toList();
    final hasReadableText = lower.length >= 20 && words.length >= 3;

    final keywords = type == 'sakit' ? _sickKeywords : _permissionKeywords;
    final matched = <String>[];
    for (final kw in keywords) {
      if (lower.contains(kw)) {
        matched.add(kw);
      }
    }

    var identityMatched = false;
    final cleanNim = (studentNim ?? '').trim().toLowerCase();
    if (cleanNim.length >= 4 && lower.contains(cleanNim)) {
      identityMatched = true;
    }
    if (!identityMatched && studentName != null) {
      final nameTokens = studentName
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((t) => t.length >= 3);
      for (final token in nameTokens) {
        if (lower.contains(token)) {
          identityMatched = true;
          break;
        }
      }
    }

    final passed = hasReadableText && matched.isNotEmpty;
    final docLabel = type == 'sakit' ? 'Surat Sakit' : 'Surat Izin';
    final truncated =
        cleaned.length > 1500 ? '${cleaned.substring(0, 1500)}...' : cleaned;

    final String summary;
    if (!hasReadableText) {
      summary = 'Teks dokumen tidak terbaca jelas oleh OCR — perlu cek manual';
    } else if (matched.isEmpty) {
      summary =
          'Teks terbaca, tetapi tidak ditemukan kata kunci $docLabel — cek manual';
    } else {
      final kwPreview = matched.take(3).join(', ');
      summary = identityMatched
          ? 'Bukti terbaca ($docLabel: $kwPreview) • Identitas mahasiswa cocok'
          : 'Bukti terbaca ($docLabel: $kwPreview)';
    }

    return OcrAnalysisResult(
      hasReadableText: hasReadableText,
      matchedKeywords: matched,
      identityMatched: identityMatched,
      passed: passed,
      summary: summary,
      truncatedText: truncated,
    );
  }

  /// Mengevaluasi seluruh indikator kelayakan sebuah pengajuan dispensasi.
  static DispensationEvaluation evaluate(
    DispensationEntity d, {
    Set<int>? scheduledWeekdays,
    int priorApprovedCount = 0,
    DateTime? referenceNow,
  }) {
    final checks = <DispensationCheckItem>[];

    // 1. Lampiran Bukti
    final hasAttachment =
        d.documentPath != null && d.documentPath!.trim().isNotEmpty;
    checks.add(DispensationCheckItem(
      label: 'Lampiran Bukti',
      passed: hasAttachment,
      detail: hasAttachment
          ? 'Foto bukti terlampir'
          : 'Lampiran bukti belum tersedia',
    ));

    // 2. Verifikasi OCR Bukti
    final ocrPassed = d.ocrPassed == true;
    final rawOcrSummary = (d.ocrSummary ?? '').trim();
    checks.add(DispensationCheckItem(
      label: 'Verifikasi OCR Bukti',
      passed: ocrPassed,
      detail: rawOcrSummary.isNotEmpty
          ? rawOcrSummary
          : (ocrPassed
              ? 'Bukti surat terverifikasi OCR'
              : 'Lampiran belum diverifikasi OCR — cek manual'),
    ));

    // 3. Ketepatan Waktu
    final submittedAt = d.createdAt ?? referenceNow ?? DateTime.now();
    final submittedDay =
        DateTime(submittedAt.year, submittedAt.month, submittedAt.day);
    final absenceDay =
        DateTime(d.absenceDate.year, d.absenceDate.month, d.absenceDate.day);
    final daysAfterAbsence = submittedDay.difference(absenceDay).inDays;
    final timely =
        daysAfterAbsence >= -maxEarlyDays && daysAfterAbsence <= maxLateDays;
    final String timeDetail;
    if (daysAfterAbsence > maxLateDays) {
      timeDetail =
          'Pengajuan susulan terlambat ($daysAfterAbsence hari setelah kuliah)';
    } else if (daysAfterAbsence < -maxEarlyDays) {
      timeDetail =
          'Diajukan terlalu jauh (${daysAfterAbsence.abs()} hari sebelum kuliah)';
    } else if (daysAfterAbsence <= 0) {
      timeDetail = 'Diajukan tepat waktu (sebelum / di hari kuliah)';
    } else {
      timeDetail = 'Diajukan H+$daysAfterAbsence (dalam batas H+$maxLateDays)';
    }
    checks.add(DispensationCheckItem(
      label: 'Ketepatan Waktu',
      passed: timely,
      detail: timeDetail,
    ));

    // 4. Kecocokan Jadwal (bila informasi hari jadwal tersedia)
    if (scheduledWeekdays != null && scheduledWeekdays.isNotEmpty) {
      final scheduleMatched =
          scheduledWeekdays.contains(d.absenceDate.weekday);
      checks.add(DispensationCheckItem(
        label: 'Kecocokan Jadwal',
        passed: scheduleMatched,
        detail: scheduleMatched
            ? 'Sesuai hari jadwal mata kuliah'
            : 'Tanggal tidak cocok dengan hari jadwal mata kuliah',
      ));
    }

    // 5. Frekuensi Dispensasi di mata kuliah ini
    final lowFrequency = priorApprovedCount < maxApprovedBeforeFlag;
    checks.add(DispensationCheckItem(
      label: 'Frekuensi Dispensasi',
      passed: lowFrequency,
      detail: lowFrequency
          ? (priorApprovedCount == 0
              ? 'Pengajuan pertama di mata kuliah ini'
              : 'Baru $priorApprovedCount kali disetujui di matkul ini')
          : 'Sudah $priorApprovedCount kali disetujui sebelumnya — cek manual',
    ));

    // 6. Kejelasan Alasan
    final trimmedReason = d.reason.trim();
    final reasonWords = trimmedReason
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final clearReason =
        trimmedReason.length >= minClearReasonLength && reasonWords >= 2;
    checks.add(DispensationCheckItem(
      label: 'Kejelasan Alasan',
      passed: clearReason,
      detail: clearReason
          ? 'Alasan tertulis jelas'
          : 'Alasan terlalu singkat — mohon periksa manual',
    ));

    final passedCount = checks.where((c) => c.passed).length;
    final score = (passedCount * 100 / checks.length).round();
    final warnings =
        checks.where((c) => !c.passed).map((c) => c.detail).toList();

    return DispensationEvaluation(
      recommendedApprove: checks.every((c) => c.passed),
      score: score,
      checks: checks,
      warnings: warnings,
    );
  }
}
