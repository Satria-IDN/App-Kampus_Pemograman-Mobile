import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../../domain/services/dispensation_evaluator.dart';

/// Layanan OCR lokal di perangkat (Google ML Kit Text Recognition) untuk membaca
/// isi foto surat izin / sakit mahasiswa sebelum dikirim ke dosen.
class DispensationOcrService {
  Future<OcrAnalysisResult> scanImageFile({
    required String filePath,
    required String type,
    String? studentName,
    String? studentNim,
  }) async {
    TextRecognizer? recognizer;
    try {
      recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      final inputImage = InputImage.fromFilePath(filePath);
      final recognized = await recognizer.processImage(inputImage);
      return DispensationEvaluator.analyzeOcrText(
        rawText: recognized.text,
        type: type,
        studentName: studentName,
        studentNim: studentNim,
      );
    } catch (_) {
      return const OcrAnalysisResult(
        hasReadableText: false,
        matchedKeywords: <String>[],
        identityMatched: false,
        passed: false,
        summary: 'Pemindaian OCR tidak tersedia — akan dicek manual oleh dosen.',
        truncatedText: '',
      );
    } finally {
      await recognizer?.close();
    }
  }
}
