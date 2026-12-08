import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/simple_charts.dart';
import '../../data/services/grade_excel_exporter.dart';
import '../../domain/entities/grade_entities.dart';

/// Nilai mahasiswa per mata kuliah, lengkap dengan grafik yang sama dengan milik dosen:
/// sebaran nilai kelas (huruf milik mahasiswa ditebalkan) dan perbandingan nilai
/// mahasiswa dengan rata-rata kelas per komponen.
class MyGradesSection extends StatefulWidget {
  final List<MyCourseGrade> grades;
  final String studentName;
  final String nim;
  final String? ipk;
  final String? totalSks;

  const MyGradesSection({
    super.key,
    required this.grades,
    this.studentName = 'Mahasiswa',
    this.nim = '-',
    this.ipk,
    this.totalSks,
  });

  @override
  State<MyGradesSection> createState() => _MyGradesSectionState();
}

class _MyGradesSectionState extends State<MyGradesSection> {
  bool _exporting = false;

  Color _letterColor(String? letter) => gradeLetterColors[letter] ?? AppColors.textGrey;

  String _score(double? v) {
    if (v == null) return '-';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  String _percent(double w) => w == w.roundToDouble() ? w.toStringAsFixed(0) : w.toStringAsFixed(1);

  Future<void> _exportExcel() async {
    if (widget.grades.isEmpty || _exporting) return;

    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;

    setState(() => _exporting = true);
    try {
      final result = await GradeExcelExporter.exportStudentGrades(
        studentName: widget.studentName,
        nim: widget.nim,
        ipk: widget.ipk,
        totalSks: widget.totalSks,
        grades: widget.grades,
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Nilai Mata Kuliah',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.badgeGreen,
                backgroundColor: AppColors.badgeGreen.withValues(alpha: 0.10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _exporting ? null : _exportExcel,
              icon: _exporting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.badgeGreen),
                    )
                  : const Icon(Icons.table_view_rounded, size: 15),
              label: const Text(
                'Ekspor Excel',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Nilai dari dosen pengampu, beserta grafik yang sama dengan milik dosen.',
          style: TextStyle(fontSize: 11, color: AppColors.textGrey),
        ),
        const SizedBox(height: 10),
        ...widget.grades.expand((g) => [_buildCard(g), const SizedBox(height: 10)]),
      ],
    );
  }

  Widget _buildCard(MyCourseGrade g) {
    final letter = g.letter;
    final color = _letterColor(letter);
    final finalScore = g.finalScore;
    final w = g.weights;

    final components = <({String label, double? mine, double weight})>[
      (label: 'Tugas', mine: g.tugas, weight: w.tugas),
      (label: 'Kuis', mine: g.kuis, weight: w.kuis),
      (label: 'UTS', mine: g.uts, weight: w.uts),
      (label: 'UAS', mine: g.uas, weight: w.uas),
    ].where((c) => c.weight > 0).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                    ),
                    Text('${g.code} • ${g.sks} SKS', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Text(
                  letter ?? '-',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: components
                .map((c) => _chip('${c.label} ${_score(c.mine)} (${_percent(c.weight)}%)'))
                .toList(),
          ),
          const SizedBox(height: 8),
          Text(
            finalScore == null
                ? (g.hasAnyScore ? 'Nilai akhir: menunggu komponen lain' : 'Nilai belum diinput dosen')
                : 'Nilai akhir: ${finalScore.toStringAsFixed(1)}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark),
          ),
          if (g.classCompleteCount > 0) ...[
            const SizedBox(height: 14),
            Text(
              'Sebaran nilai kelas (${g.classCompleteCount} mahasiswa dinilai)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 8),
            DonutChart(
              size: 112,
              centerText: letter == null ? null : 'Nilai\nAnda $letter',
              highlightLabel: letter,
              slices: GradeCalculator.letters
                  .map((l) => PieSlice(l, (g.classDistribution[l] ?? 0).toDouble(), gradeLetterColors[l]!))
                  .toList(),
            ),
            if (g.classAverage != null) ...[
              const SizedBox(height: 4),
              Text(
                'Rata-rata kelas: ${g.classAverage!.toStringAsFixed(1)}',
                style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
              ),
            ],
          ],
          if (g.hasAnyScore && components.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Nilai Anda dibanding rata-rata kelas',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 8),
            ...components.map((c) => _compareRow(c.label, c.mine, g.classComponentAverages[c.label])),
            const SizedBox(height: 4),
            const ChartLegend(items: [
              LegendItem(AppColors.primary, 'Nilai Anda'),
              LegendItem(Color(0xFF94A3B8), 'Rata-rata kelas'),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _compareRow(String label, double? mine, double? classAvg) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
          ),
          Expanded(
            child: Column(
              children: [
                _bar(mine, AppColors.primary),
                const SizedBox(height: 3),
                _bar(classAvg, const Color(0xFF94A3B8)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_score(mine), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                Text(_score(classAvg), style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(double? value, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: value == null ? 0 : (value / 100).clamp(0.0, 1.0),
        minHeight: 6,
        backgroundColor: const Color(0xFFF1F5F9),
        color: color,
      ),
    );
  }

  Widget _chip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textDark)),
    );
  }
}
