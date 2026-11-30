import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Warna huruf nilai (dipakai bersama oleh layar dosen dan mahasiswa).
const Map<String, Color> gradeLetterColors = {
  'A': Color(0xFF16A34A),
  'B': Color(0xFF84CC16),
  'C': Color(0xFFF59E0B),
  'D': Color(0xFFF97316),
  'E': Color(0xFFDC2626),
};

// ==========================================
// DIAGRAM LINGKARAN (DONUT)
// ==========================================
class PieSlice {
  final String label;
  final double value;
  final Color color;

  const PieSlice(this.label, this.value, this.color);
}

/// Diagram lingkaran dengan legenda. [highlightLabel] menebalkan satu irisan
/// (misalnya huruf nilai milik mahasiswa).
class DonutChart extends StatelessWidget {
  final List<PieSlice> slices;
  final double size;
  final String? centerText;
  final String? highlightLabel;

  const DonutChart({
    super.key,
    required this.slices,
    this.size = 130,
    this.centerText,
    this.highlightLabel,
  });

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<double>(0, (sum, s) => sum + s.value);

    return Row(
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size(size, size),
                painter: _DonutPainter(slices, total, highlightLabel),
              ),
              if (centerText != null)
                Text(
                  centerText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: slices.map((s) {
              final pct = total <= 0 ? 0 : s.value / total * 100;
              final highlighted = s.label == highlightLabel;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${s.label}: ${s.value.toStringAsFixed(0)} (${pct.toStringAsFixed(0)}%)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: highlighted ? FontWeight.bold : FontWeight.w500,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<PieSlice> slices;
  final double total;
  final String? highlight;

  _DonutPainter(this.slices, this.total, this.highlight);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.17;
    final inset = stroke * 0.65 + 2;
    final rect = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);

    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        2 * math.pi,
        false,
        Paint()
          ..color = const Color(0xFFE2E8F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    var start = -math.pi / 2;
    for (final s in slices) {
      if (s.value <= 0) continue;
      final sweep = 2 * math.pi * (s.value / total);
      final paint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.label == highlight ? stroke * 1.35 : stroke;
      canvas.drawArc(rect, start, math.max(sweep - 0.03, 0.01), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.slices != slices || old.total != total || old.highlight != highlight;
}

// ==========================================
// DIAGRAM BATANG (TUMPUK)
// ==========================================
class BarSegment {
  final double value;
  final Color color;

  const BarSegment(this.value, this.color);
}

class BarGroup {
  final String label;
  final String? topLabel;
  final List<BarSegment> segments;

  const BarGroup({required this.label, this.topLabel, required this.segments});

  double get total => segments.fold<double>(0, (sum, s) => sum + s.value);
}

/// Diagram batang bertumpuk. Segmen pertama berada di paling bawah.
/// Bila batangnya banyak, diagram bisa digeser ke samping.
class StackedBarChart extends StatelessWidget {
  final List<BarGroup> groups;
  final double barAreaHeight;
  final double barWidth;
  final double? maxValue;

  const StackedBarChart({
    super.key,
    required this.groups,
    this.barAreaHeight = 110,
    this.barWidth = 26,
    this.maxValue,
  });

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();

    final computedMax = groups.map((g) => g.total).fold<double>(0, math.max);
    final effectiveMax = (maxValue ?? computedMax) <= 0 ? 1.0 : (maxValue ?? computedMax);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: groups.map((g) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 14,
                  child: Text(
                    g.topLabel ?? '',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textDark),
                  ),
                ),
                SizedBox(
                  width: barWidth,
                  height: barAreaHeight,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: g.segments.reversed
                        .where((s) => s.value > 0)
                        .map((s) => Container(
                              width: barWidth,
                              height: s.value / effectiveMax * barAreaHeight,
                              color: s.color,
                            ))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: barWidth + 8,
                  child: Text(
                    g.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ==========================================
// LEGENDA
// ==========================================
class LegendItem {
  final Color color;
  final String label;

  const LegendItem(this.color, this.label);
}

class ChartLegend extends StatelessWidget {
  final List<LegendItem> items;

  const ChartLegend({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: items
          .map((i) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: i.color, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 5),
                  Text(i.label, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
                ],
              ))
          .toList(),
    );
  }
}
