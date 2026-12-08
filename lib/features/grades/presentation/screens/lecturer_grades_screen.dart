import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/repositories/grade_repository_impl.dart';
import '../../data/services/grade_excel_exporter.dart';
import '../../domain/entities/grade_entities.dart';
import '../../domain/usecases/grade_usecases.dart';

/// Layar dosen: menentukan bobot nilai (persen) dan mengisi nilai seluruh
/// peserta sebuah mata kuliah.
class LecturerGradesScreen extends StatefulWidget {
  final String courseId;
  final String courseCode;
  final String courseName;

  const LecturerGradesScreen({
    super.key,
    required this.courseId,
    required this.courseCode,
    required this.courseName,
  });

  @override
  State<LecturerGradesScreen> createState() => _LecturerGradesScreenState();
}

class _LecturerGradesScreenState extends State<LecturerGradesScreen> {
  static const List<String> _componentLabels = ['Tugas', 'Kuis', 'UTS', 'UAS'];

  final GradeRepositoryImpl _repo = GradeRepositoryImpl();
  late final GetCourseGradeSheet _getSheet = GetCourseGradeSheet(_repo);
  late final SaveGrades _saveGrades = SaveGrades(_repo);
  late final SaveGradeWeights _saveWeights = SaveGradeWeights(_repo);

  CourseGradeSheet? _sheet;
  final Map<String, List<TextEditingController>> _ctrls = {};
  final List<TextEditingController> _weightCtrls = [];
  bool _loading = true;
  bool _saving = false;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final list in _ctrls.values) {
      for (final c in list) {
        c.dispose();
      }
    }
    _ctrls.clear();
    for (final c in _weightCtrls) {
      c.dispose();
    }
    _weightCtrls.clear();
  }

  String _format(double? v) {
    if (v == null) return '';
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }

  double? _parse(String text) {
    final t = text.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  /// Bobot sesuai isian saat ini (isian kosong atau tidak valid dihitung 0).
  GradeWeights get _weightsNow => GradeWeights(
        tugas: _parse(_weightCtrls[0].text) ?? 0,
        kuis: _parse(_weightCtrls[1].text) ?? 0,
        uts: _parse(_weightCtrls[2].text) ?? 0,
        uas: _parse(_weightCtrls[3].text) ?? 0,
      );

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sheet = await _getSheet(widget.courseId, widget.courseName);
      if (!mounted) return;
      _disposeControllers();

      final w = sheet.weights;
      for (final v in [w.tugas, w.kuis, w.uts, w.uas]) {
        _weightCtrls.add(TextEditingController(text: _format(v)));
      }
      for (final s in sheet.students) {
        _ctrls[s.studentId] = [
          TextEditingController(text: _format(s.tugas)),
          TextEditingController(text: _format(s.kuis)),
          TextEditingController(text: _format(s.uts)),
          TextEditingController(text: _format(s.uas)),
        ];
      }
      setState(() {
        _sheet = sheet;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  StudentGrade _current(StudentGrade base) {
    final c = _ctrls[base.studentId]!;
    return StudentGrade(
      studentId: base.studentId,
      name: base.name,
      nim: base.nim,
      tugas: _parse(c[0].text),
      kuis: _parse(c[1].text),
      uts: _parse(c[2].text),
      uas: _parse(c[3].text),
      weights: _weightsNow,
    );
  }

  Future<void> _save() async {
    final sheet = _sheet;
    if (sheet == null) return;
    final messenger = ScaffoldMessenger.of(context);

    void fail(String message) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.badgeRed, content: Text(message)));
    }

    // Bobot: harus angka dan berjumlah 100
    for (final c in _weightCtrls) {
      final t = c.text.trim();
      if (t.isNotEmpty && _parse(t) == null) {
        fail('Bobot harus berupa angka.');
        return;
      }
    }
    final weights = _weightsNow;
    if (!weights.isValid) {
      fail('Total bobot harus 100% (sekarang ${_format(weights.total)}%).');
      return;
    }

    // Nilai yang diisi tetapi bukan angka ditolak sebelum dikirim
    for (final s in sheet.students) {
      for (final c in _ctrls[s.studentId]!) {
        final t = c.text.trim();
        if (t.isNotEmpty && _parse(t) == null) {
          fail('Nilai ${s.name} bukan angka yang valid.');
          return;
        }
      }
    }

    setState(() => _saving = true);
    try {
      await _saveWeights(widget.courseId, weights);
      await _saveGrades(widget.courseId, sheet.students.map(_current).toList());
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
        backgroundColor: AppColors.badgeGreen,
        content: Text('Bobot dan nilai tersimpan.'),
      ));
    } catch (e) {
      if (!mounted) return;
      fail('$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exportExcel() async {
    final sheet = _sheet;
    if (sheet == null || sheet.students.isEmpty || _exporting) return;

    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;

    setState(() => _exporting = true);
    try {
      final weights = _weightsNow.isValid ? _weightsNow : sheet.weights;
      final liveSheet = CourseGradeSheet(
        courseId: sheet.courseId,
        courseName: sheet.courseName,
        weights: weights,
        students: sheet.students.map((s) {
          final c = _ctrls[s.studentId]!;
          return StudentGrade(
            studentId: s.studentId,
            name: s.name,
            nim: s.nim,
            tugas: _parse(c[0].text),
            kuis: _parse(c[1].text),
            uts: _parse(c[2].text),
            uas: _parse(c[3].text),
            weights: weights,
          );
        }).toList(),
      );

      final result = await GradeExcelExporter.exportCourseGrades(
        courseCode: widget.courseCode,
        sheet: liveSheet,
        shareOrigin: origin,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeGreen,
          content: Text('File Excel siap dibagikan: ${result.fileName}'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text('Gagal ekspor Excel: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Color _letterColor(String? letter) {
    switch (letter) {
      case 'A':
      case 'B':
        return AppColors.badgeGreen;
      case 'C':
        return AppColors.badgeOrange;
      case 'D':
      case 'E':
        return AppColors.badgeRed;
      default:
        return AppColors.textGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        title: Text(
          'Nilai ${widget.courseCode}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_sheet != null && _sheet!.students.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.badgeGreen,
                  backgroundColor: AppColors.badgeGreen.withValues(alpha: 0.10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _exporting ? null : _exportExcel,
                icon: _exporting
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.badgeGreen),
                      )
                    : const Icon(Icons.table_view_rounded, size: 17),
                label: const Text(
                  'Excel',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: _sheet == null || _sheet!.students.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.save_rounded, color: Colors.white, size: 18),
                    label: const Text(
                      'Simpan Bobot & Nilai',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Gagal memuat nilai.\n$_error\n\nPastikan SQL nilai.sql dan bobot_nilai.sql sudah dijalankan.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.badgeRed),
              ),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _load, child: const Text('Coba lagi')),
            ],
          ),
        ),
      );
    }

    final sheet = _sheet!;
    if (sheet.students.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Belum ada peserta terdaftar (KRS) di mata kuliah ini. Minta admin mendaftarkan mahasiswa lewat tab Matkul.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textGrey),
          ),
        ),
      );
    }

    // Ringkasan dihitung dari isian saat ini, sehingga ikut berubah saat mengetik
    final current = sheet.students.map(_current).toList();
    final finals = current.map((s) => s.finalScore).whereType<double>().toList();
    final average = finals.isEmpty ? null : finals.reduce((a, b) => a + b) / finals.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Text(
          widget.courseName,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
        ),
        const SizedBox(height: 10),
        _buildWeightsCard(),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _summaryItem('${sheet.students.length}', 'Peserta'),
              _summaryItem('${finals.length}', 'Nilai lengkap'),
              _summaryItem(average == null ? '-' : average.toStringAsFixed(1), 'Rata-rata akhir'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...sheet.students.expand((s) => [_buildStudentCard(s), const SizedBox(height: 10)]),
      ],
    );
  }

  Widget _buildWeightsCard() {
    final weights = _weightsNow;
    final ok = weights.isValid;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ok ? const Color(0xFFE2E8F0) : AppColors.badgeRed),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bobot penilaian (%)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
          ),
          const SizedBox(height: 2),
          const Text(
            'Ditentukan dosen untuk mata kuliah ini. Total harus 100. Bobot 0 berarti komponen tidak dipakai.',
            style: TextStyle(fontSize: 11, color: AppColors.textGrey),
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(4, (i) => _numberField('${_componentLabels[i]} %', _weightCtrls[i])),
          ),
          const SizedBox(height: 8),
          Text(
            ok ? 'Total: ${_format(weights.total)}%' : 'Total: ${_format(weights.total)}% (harus 100%)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: ok ? AppColors.badgeGreen : AppColors.badgeRed,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String value, String label) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primary)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
      ],
    );
  }

  Widget _buildStudentCard(StudentGrade base) {
    final cur = _current(base);
    final f = cur.finalScore;
    final letter = cur.letter;
    final color = _letterColor(letter);
    final ctrls = _ctrls[base.studentId]!;
    final w = cur.weights;
    final weightList = [w.tugas, w.kuis, w.uts, w.uas];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      base.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                    ),
                    Text('NIM ${base.nim}', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  letter ?? '-',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(
              4,
              (i) => _numberField(_componentLabels[i], ctrls[i], enabled: weightList[i] > 0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            f == null ? 'Nilai akhir: belum lengkap' : 'Nilai akhir: ${f.toStringAsFixed(1)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: f == null ? AppColors.textGrey : AppColors.textDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _numberField(String label, TextEditingController controller, {bool enabled = true}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            filled: true,
            fillColor: enabled ? const Color(0xFFF8FAFC) : const Color(0xFFF1F5F9),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
          ),
        ),
      ),
    );
  }
}
