import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../data/services/dispensation_ocr_service.dart';
import '../../domain/entities/dispensation_entity.dart';
import '../../domain/services/dispensation_evaluator.dart';

class DispensationCourseOption {
  final String id;
  final String label;
  const DispensationCourseOption({required this.id, required this.label});
}

const List<String> _shortMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

String _formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} ${_shortMonths[d.month - 1]} ${d.year}';

/// Form pengajuan izin / sakit oleh mahasiswa dengan lampiran foto wajib
/// dan pemindaian OCR lokal (Google ML Kit) untuk membantu verifikasi dosen.
class DispensationFormSheet extends StatefulWidget {
  final String studentId;
  final String? studentName;
  final String? studentNim;
  final List<DispensationCourseOption> courses;
  final Future<void> Function(NewDispensation input) onSubmit;

  const DispensationFormSheet({
    super.key,
    required this.studentId,
    this.studentName,
    this.studentNim,
    required this.courses,
    required this.onSubmit,
  });

  @override
  State<DispensationFormSheet> createState() => _DispensationFormSheetState();
}

class _DispensationFormSheetState extends State<DispensationFormSheet> {
  late final TextEditingController _reasonCtrl;
  final DispensationOcrService _ocrService = DispensationOcrService();

  String? _courseId;
  late DateTime _date;
  String _type = 'izin';
  Uint8List? _docBytes;
  String? _docName;
  String? _docExt;
  OcrAnalysisResult? _ocrResult;
  bool _scanningOcr = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reasonCtrl = TextEditingController();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    if (widget.courses.length == 1) _courseId = widget.courses.first.id;
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today.subtract(const Duration(days: 30)),
      lastDate: today.add(const Duration(days: 30)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickDocument(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 75,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _docBytes = bytes;
        _docName = picked.name;
        _docExt = picked.name.contains('.') ? picked.name.split('.').last : 'jpg';
        _scanningOcr = true;
        _ocrResult = null;
        _error = null;
      });

      final ocr = await _ocrService.scanImageFile(
        filePath: picked.path,
        type: _type,
        studentName: widget.studentName,
        studentNim: widget.studentNim,
      );
      if (!mounted) return;
      setState(() {
        _ocrResult = ocr;
        _scanningOcr = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanningOcr = false;
        _error = ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal memilih berkas foto bukti.',
        );
      });
    }
  }

  void _changeType(String nextType) {
    if (_type == nextType) return;
    setState(() {
      _type = nextType;
      final prevOcr = _ocrResult;
      if (prevOcr != null && prevOcr.truncatedText.isNotEmpty) {
        _ocrResult = DispensationEvaluator.analyzeOcrText(
          rawText: prevOcr.truncatedText,
          type: nextType,
          studentName: widget.studentName,
          studentNim: widget.studentNim,
        );
      }
    });
  }

  Future<void> _submit() async {
    if (_courseId == null) {
      setState(() => _error = 'Pilih mata kuliah.');
      return;
    }
    if (_docBytes == null || _docBytes!.isEmpty) {
      setState(() => _error = 'Lampiran foto surat bukti wajib diunggah.');
      return;
    }
    if (_scanningOcr) {
      setState(() => _error = 'Tunggu sebentar, sistem sedang memindai surat bukti...');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final ocr = _ocrResult;
    final previewEval = DispensationEvaluator.evaluate(
      DispensationEntity(
        id: '',
        studentId: widget.studentId,
        studentName: widget.studentName,
        studentNim: widget.studentNim,
        courseId: _courseId!,
        courseCode: '',
        courseName: '',
        absenceDate: _date,
        type: _type,
        reason: _reasonCtrl.text,
        status: 'pending',
        documentPath: 'pending-upload',
        ocrText: ocr?.truncatedText,
        ocrSummary: ocr?.summary,
        ocrPassed: ocr?.passed,
        createdAt: DateTime.now(),
      ),
    );

    try {
      await widget.onSubmit(
        NewDispensation(
          studentId: widget.studentId,
          courseId: _courseId!,
          absenceDate: _date,
          type: _type,
          reason: _reasonCtrl.text,
          documentBytes: _docBytes,
          documentExtension: _docExt,
          ocrText: ocr?.truncatedText,
          ocrSummary: ocr?.summary,
          ocrPassed: ocr?.passed,
          systemScore: previewEval.score,
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal mengirim pengajuan dispensasi. Silakan coba lagi.',
        );
      });
    }
  }

  InputDecoration _decoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
    );
  }

  Widget _buildOcrStatusBanner() {
    if (_scanningOcr) {
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Memindai teks surat bukti (OCR)...',
                style: TextStyle(fontSize: 11.5, color: AppColors.textDark),
              ),
            ),
          ],
        ),
      );
    }

    final ocr = _ocrResult;
    if (ocr == null) return const SizedBox.shrink();

    final ok = ocr.passed;
    final bg = ok ? const Color(0xFFF0FDF4) : const Color(0xFFFFF7ED);
    final border = ok ? const Color(0xFFBBF7D0) : const Color(0xFFFED7AA);
    final accent = ok ? AppColors.badgeGreen : AppColors.badgeOrange;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.verified_rounded : Icons.manage_search_rounded,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok ? 'OCR Terverifikasi' : 'Perlu Cek Manual Dosen',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  ocr.summary,
                  style: const TextStyle(fontSize: 11, color: AppColors.textDark),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ajukan Izin / Sakit',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 4),
            const Text(
              'Lampiran foto surat bukti wajib diunggah dan dipindai otomatis sebelum ditinjau dosen pengampu.',
              style: TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _courseId,
              isExpanded: true,
              decoration: _decoration('Mata kuliah'),
              items: widget.courses
                  .map((c) => DropdownMenuItem<String>(
                        value: c.id,
                        child: Text(c.label, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _courseId = v),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _pickDate,
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text('Tanggal tidak hadir: ${_formatDate(_date)}'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Izin'),
                  selected: _type == 'izin',
                  onSelected: (_) => _changeType('izin'),
                ),
                ChoiceChip(
                  label: const Text('Sakit'),
                  selected: _type == 'sakit',
                  onSelected: (_) => _changeType('sakit'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonCtrl,
              minLines: 2,
              maxLines: 4,
              decoration: _decoration(
                'Alasan',
                hint: 'Contoh: demam tinggi sejak kemarin, surat dokter terlampir',
              ),
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Text(
                  'Lampiran Foto Surat Bukti',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textDark,
                  ),
                ),
                SizedBox(width: 6),
                Text(
                  '*Wajib',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppColors.badgeRed,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_docBytes == null)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : () => _pickDocument(ImageSource.camera),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.photo_camera_rounded, size: 18),
                      label: const Text('Kamera', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : () => _pickDocument(ImageSource.gallery),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.photo_library_rounded, size: 18),
                      label: const Text('Galeri', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _docBytes!,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _docName ?? 'Lampiran surat bukti',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Hapus lampiran',
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.badgeRed),
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                                _docBytes = null;
                                _docName = null;
                                _docExt = null;
                                _ocrResult = null;
                                _scanningOcr = false;
                              }),
                    ),
                  ],
                ),
              ),
              _buildOcrStatusBanner(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(fontSize: 12, color: AppColors.badgeRed)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: (_saving || _scanningOcr) ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        'Kirim Pengajuan',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
