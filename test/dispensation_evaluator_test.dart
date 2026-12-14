import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/features/dispensations/domain/entities/dispensation_entity.dart';
import 'package:tugas_akhir/features/dispensations/domain/repositories/dispensation_repository.dart';
import 'package:tugas_akhir/features/dispensations/domain/services/dispensation_evaluator.dart';
import 'package:tugas_akhir/features/dispensations/domain/usecases/dispensation_usecases.dart';

class _FakeDispensationRepository implements DispensationRepository {
  NewDispensation? lastSubmitted;
  List<String>? lastBatchIds;
  bool? lastBatchApprove;
  String? lastBatchReviewerId;
  String? lastBatchNote;

  @override
  Future<void> submit(NewDispensation input) async {
    lastSubmitted = input;
  }

  @override
  Future<List<DispensationEntity>> getForStudent(String studentId) async => const [];

  @override
  Future<List<DispensationEntity>> getByCourses(
    List<String> courseIds, {
    String? status,
  }) async =>
      const [];

  @override
  Future<void> review({
    required String id,
    required bool approve,
    required String reviewerId,
    String? note,
  }) async {}

  @override
  Future<void> reviewBatch({
    required List<String> ids,
    required bool approve,
    required String reviewerId,
    String? note,
  }) async {
    lastBatchIds = ids;
    lastBatchApprove = approve;
    lastBatchReviewerId = reviewerId;
    lastBatchNote = note;
  }

  @override
  Future<String?> getDocumentUrl(String path) async => null;
}

void main() {
  group('SubmitDispensation & BatchReviewDispensations', () {
    test('menolak pengajuan bila lampiran foto kosong atau null', () async {
      final repo = _FakeDispensationRepository();
      final submit = SubmitDispensation(repo);
      final today = DateTime.now();

      await expectLater(
        () => submit(
          NewDispensation(
            studentId: 's1',
            courseId: 'c1',
            absenceDate: today,
            type: 'sakit',
            reason: 'Demam tinggi sejak tadi malam',
          ),
        ),
        throwsA(contains('wajib diunggah')),
      );

      await expectLater(
        () => submit(
          NewDispensation(
            studentId: 's1',
            courseId: 'c1',
            absenceDate: today,
            type: 'izin',
            reason: 'Izin keperluan keluarga mendadak',
            documentBytes: Uint8List(0),
          ),
        ),
        throwsA(contains('wajib diunggah')),
      );

      expect(repo.lastSubmitted, isNull);
    });

    test('menerima pengajuan bila lampiran terisi dan meneruskan field OCR', () async {
      final repo = _FakeDispensationRepository();
      final submit = SubmitDispensation(repo);
      final today = DateTime.now();

      await submit(
        NewDispensation(
          studentId: 's1',
          courseId: 'c1',
          absenceDate: today,
          type: 'sakit',
          reason: 'Demam tinggi, surat dokter terlampir',
          documentBytes: Uint8List.fromList([1, 2, 3, 4]),
          documentExtension: 'jpg',
          ocrText: 'SURAT KETERANGAN SAKIT Dokter klinik',
          ocrSummary: 'Bukti terbaca (Surat Sakit)',
          ocrPassed: true,
          systemScore: 100,
        ),
      );

      expect(repo.lastSubmitted, isNotNull);
      expect(repo.lastSubmitted!.ocrPassed, isTrue);
      expect(repo.lastSubmitted!.systemScore, 100);
    });

    test('BatchReviewDispensations tidak memanggil repo bila ids kosong', () async {
      final repo = _FakeDispensationRepository();
      final batch = BatchReviewDispensations(repo);

      await batch(ids: const [], approve: true, reviewerId: 'd1');
      expect(repo.lastBatchIds, isNull);

      await batch(
        ids: const ['id1', 'id2'],
        approve: true,
        reviewerId: 'd1',
        note: 'Lolos cek',
      );
      expect(repo.lastBatchIds, ['id1', 'id2']);
      expect(repo.lastBatchApprove, isTrue);
      expect(repo.lastBatchReviewerId, 'd1');
    });
  });

  group('DispensationEvaluator.analyzeOcrText', () {
    test('meloloskan teks surat dokter yang valid dan mencocokkan nama/NIM', () {
      final res = DispensationEvaluator.analyzeOcrText(
        rawText: 'KLINIK PRATAMA SEHAT\nSurat Keterangan Sakit\nNama: Satria Wijaya (20240801048)\nDiagnosa pasien memerlukan istirahat 2 hari. dr. Budi',
        type: 'sakit',
        studentName: 'Satria Wijaya',
        studentNim: '20240801048',
      );

      expect(res.hasReadableText, isTrue);
      expect(res.identityMatched, isTrue);
      expect(res.passed, isTrue);
      expect(res.matchedKeywords, isNotEmpty);
      expect(res.summary, contains('Identitas mahasiswa cocok'));
    });

    test('meloloskan teks surat izin kegiatan/keluarga yang relevan', () {
      final res = DispensationEvaluator.analyzeOcrText(
        rawText: 'Surat Permohonan Izin Mengikuti Lomba Nasional dari Panitia Universitas',
        type: 'izin',
        studentName: 'Budi Santoso',
        studentNim: '20240801999',
      );

      expect(res.hasReadableText, isTrue);
      expect(res.passed, isTrue);
      expect(res.matchedKeywords, containsAll(<String>['surat', 'izin']));
    });

    test('menandai teks kosong/pendek atau tidak relevan sebagai cek manual', () {
      final emptyRes = DispensationEvaluator.analyzeOcrText(
        rawText: '   ok  ',
        type: 'sakit',
      );
      expect(emptyRes.hasReadableText, isFalse);
      expect(emptyRes.passed, isFalse);

      final irrelevantRes = DispensationEvaluator.analyzeOcrText(
        rawText: 'Struk belanja minimarket kopi gula roti air mineral total 45000',
        type: 'sakit',
      );
      expect(irrelevantRes.hasReadableText, isTrue);
      expect(irrelevantRes.passed, isFalse);
    });
  });

  group('DispensationEvaluator.evaluate', () {
    DispensationEntity makeEntity({
      String type = 'sakit',
      String reason = 'Demam tinggi dan flu, surat dokter klinik terlampir',
      String? documentPath = 's1/123.jpg',
      bool? ocrPassed = true,
      String? ocrSummary = 'Bukti terbaca (Surat Sakit: dokter, klinik)',
      DateTime? absenceDate,
      DateTime? createdAt,
    }) {
      final abs = absenceDate ?? DateTime(2026, 12, 14); // Senin (weekday 1)
      final cr = createdAt ?? DateTime(2026, 12, 14, 8, 30);
      return DispensationEntity(
        id: 'disp1',
        studentId: 's1',
        studentName: 'Satria Wijaya',
        studentNim: '20240801048',
        courseId: 'c1',
        courseCode: 'IF401',
        courseName: 'Pemrograman Perangkat Bergerak',
        absenceDate: abs,
        type: type,
        reason: reason,
        status: 'pending',
        documentPath: documentPath,
        ocrPassed: ocrPassed,
        ocrSummary: ocrSummary,
        createdAt: cr,
      );
    }

    test('merekomendasikan ACC (skor 100) bila seluruh indikator terpenuhi', () {
      final eval = DispensationEvaluator.evaluate(
        makeEntity(),
        scheduledWeekdays: const {1}, // Senin
        priorApprovedCount: 0,
      );

      expect(eval.recommendedApprove, isTrue);
      expect(eval.score, 100);
      expect(eval.warnings, isEmpty);
      expect(eval.checks.length, 6);
    });

    test('menandai perlu cek manual bila pengajuan terlambat > H+3', () {
      final eval = DispensationEvaluator.evaluate(
        makeEntity(
          absenceDate: DateTime(2026, 12, 10),
          createdAt: DateTime(2026, 12, 15), // H+5
        ),
        scheduledWeekdays: const {4}, // Kamis
        priorApprovedCount: 0,
      );

      expect(eval.recommendedApprove, isFalse);
      expect(eval.score, lessThan(100));
      expect(eval.warnings.join(' '), contains('terlambat'));
    });

    test('menandai perlu cek manual bila frekuensi izin >= 2 atau hari tidak sesuai jadwal', () {
      final eval = DispensationEvaluator.evaluate(
        makeEntity(absenceDate: DateTime(2026, 12, 15)), // Selasa (2)
        scheduledWeekdays: const {1}, // hanya Senin (1)
        priorApprovedCount: 2,
      );

      expect(eval.recommendedApprove, isFalse);
      expect(eval.warnings.length, 2);
      expect(eval.warnings.join(' '), contains('jadwal'));
      expect(eval.warnings.join(' '), contains('2 kali disetujui'));
    });

    test('menandai perlu cek manual bila alasan singkat atau OCR gagal/null', () {
      final eval = DispensationEvaluator.evaluate(
        makeEntity(
          reason: 'Sakit ya',
          ocrPassed: false,
          ocrSummary: 'Teks dokumen tidak terbaca jelas oleh OCR — perlu cek manual',
        ),
        scheduledWeekdays: const {1},
        priorApprovedCount: 0,
      );

      expect(eval.recommendedApprove, isFalse);
      expect(eval.warnings.length, 2);
      expect(eval.warnings.join(' '), contains('OCR'));
      expect(eval.warnings.join(' '), contains('Alasan terlalu singkat'));

      final nullOcrEval = DispensationEvaluator.evaluate(
        makeEntity(ocrPassed: null, ocrSummary: null),
        scheduledWeekdays: const {1},
      );
      expect(nullOcrEval.recommendedApprove, isFalse);
      expect(nullOcrEval.warnings.join(' '), contains('OCR'));
    });
  });
}
