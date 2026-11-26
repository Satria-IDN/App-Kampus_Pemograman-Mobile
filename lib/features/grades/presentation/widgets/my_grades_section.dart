import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/grade_entities.dart';

/// Nilai mahasiswa per mata kuliah beserta ringkasan kelas (data yang sama dengan milik dosen).
class MyGradesSection extends StatelessWidget {
  final List<MyCourseGrade> grades;

  const MyGradesSection({super.key, required this.grades});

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

  String _score(double? v) {
    if (v == null) return '-';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Nilai Mata Kuliah',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
        ),
        const SizedBox(height: 4),
        const Text(
          'Nilai dari dosen pengampu, beserta ringkasan seluruh kelas.',
          style: TextStyle(fontSize: 11, color: AppColors.textGrey),
        ),
        const SizedBox(height: 10),
        ...grades.expand((g) => [_buildCard(g), const SizedBox(height: 10)]),
      ],
    );
  }

  Widget _buildCard(MyCourseGrade g) {
    final letter = g.letter;
    final color = _letterColor(letter);
    final finalScore = g.finalScore;

    final dist = GradeCalculator.letters
        .map((l) => '$l ${g.classDistribution[l] ?? 0}')
        .join(' • ');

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
            children: [
              _chip('Tugas ${_score(g.tugas)}'),
              _chip('Kuis ${_score(g.kuis)}'),
              _chip('UTS ${_score(g.uts)}'),
              _chip('UAS ${_score(g.uas)}'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            finalScore == null
                ? (g.hasAnyScore ? 'Nilai akhir: menunggu komponen lain' : 'Nilai belum diinput dosen')
                : 'Nilai akhir: ${finalScore.toStringAsFixed(1)}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark),
          ),
          if (g.classCompleteCount > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Rata-rata kelas: ${g.classAverage!.toStringAsFixed(1)} (${g.classCompleteCount} mahasiswa dinilai)',
              style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
            Text('Sebaran nilai kelas: $dist', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
          ],
        ],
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
