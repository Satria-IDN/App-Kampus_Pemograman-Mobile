import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../domain/entities/dispensation_entity.dart';
import '../../domain/services/dispensation_evaluator.dart';

const List<String> _shortMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

String _formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} ${_shortMonths[d.month - 1]} ${d.year}';

/// Daftar pengajuan dispensasi yang menunggu keputusan dosen.
/// Dilengkapi indikator seleksi sistem + OCR serta tombol ACC massal untuk
/// pengajuan yang lolos semua indikator kelayakan.
class DispensationReviewSheet extends StatefulWidget {
  final List<DispensationEntity> items;
  final Future<void> Function(String id, bool approve, String? note) onReview;
  final Future<void> Function(List<String> ids, String? note)? onBatchApprove;
  final Future<String?> Function(String path) getDocumentUrl;
  final Map<String, Set<int>> courseScheduleDays;
  final Map<String, int> priorApprovedCounts;

  const DispensationReviewSheet({
    super.key,
    required this.items,
    required this.onReview,
    this.onBatchApprove,
    required this.getDocumentUrl,
    this.courseScheduleDays = const {},
    this.priorApprovedCounts = const {},
  });

  @override
  State<DispensationReviewSheet> createState() => _DispensationReviewSheetState();
}

class _DispensationReviewSheetState extends State<DispensationReviewSheet> {
  late final List<DispensationEntity> _items = List.of(widget.items);
  final Map<String, TextEditingController> _notes = {};
  String? _busyId;
  bool _batchBusy = false;
  String? _error;
  String? _successMessage;

  TextEditingController _noteFor(String id) =>
      _notes.putIfAbsent(id, () => TextEditingController());

  @override
  void dispose() {
    for (final c in _notes.values) {
      c.dispose();
    }
    super.dispose();
  }

  DispensationEvaluation _evaluateItem(DispensationEntity d) {
    final priorCount = widget.priorApprovedCounts['${d.studentId}|${d.courseId}'] ?? 0;
    return DispensationEvaluator.evaluate(
      d,
      scheduledWeekdays: widget.courseScheduleDays[d.courseId],
      priorApprovedCount: priorCount,
    );
  }

  Future<void> _review(DispensationEntity item, bool approve) async {
    setState(() {
      _busyId = item.id;
      _error = null;
      _successMessage = null;
    });
    try {
      await widget.onReview(item.id, approve, _noteFor(item.id).text);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => e.id == item.id);
        _busyId = null;
        _successMessage = approve
            ? 'Pengajuan ${item.studentName ?? 'mahasiswa'} disetujui.'
            : 'Pengajuan ${item.studentName ?? 'mahasiswa'} ditolak.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _error = ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal memproses keputusan dispensasi.',
        );
      });
    }
  }

  Future<void> _confirmBatchApprove(List<DispensationEntity> eligibleItems) async {
    final batchFn = widget.onBatchApprove;
    if (batchFn == null || eligibleItems.isEmpty || _batchBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.verified_rounded, color: AppColors.badgeGreen, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Setujui Pengajuan Layak?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          '${eligibleItems.length} pengajuan telah lolos seluruh indikator sistem '
          '(lampiran terunggah, verifikasi OCR cocok, tepat waktu, & frekuensi wajar).\n\n'
          'Pengajuan yang ditandai "Perlu Cek Manual" tidak ikut disetujui dan tetap menunggu keputusan Anda.',
          style: const TextStyle(fontSize: 12.5, color: AppColors.textDark, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: AppColors.textGrey)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.badgeGreen,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.done_all_rounded, size: 16, color: Colors.white),
            label: Text(
              'Setujui (${eligibleItems.length})',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _batchBusy = true;
      _error = null;
      _successMessage = null;
    });

    final eligibleIds = eligibleItems.map((e) => e.id).toList();
    try {
      await batchFn(
        eligibleIds,
        'Disetujui massal (lolos verifikasi sistem & OCR)',
      );
      if (!mounted) return;
      final idSet = eligibleIds.toSet();
      setState(() {
        _items.removeWhere((e) => idSet.contains(e.id));
        _batchBusy = false;
        _successMessage = '${eligibleIds.length} pengajuan layak berhasil disetujui.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _batchBusy = false;
        _error = ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal menyetujui pengajuan secara massal.',
        );
      });
    }
  }

  Future<void> _showDocument(String path) async {
    final url = await widget.getDocumentUrl(path);
    if (!mounted) return;
    if (url == null) {
      setState(() => _error = 'Lampiran tidak dapat dibuka.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
            errorBuilder: (context, error, stack) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Gagal memuat gambar lampiran.'),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.88;

    final evaluated = <({DispensationEntity item, DispensationEvaluation eval})>[
      for (final item in _items) (item: item, eval: _evaluateItem(item)),
    ];
    // Prioritaskan yang layak atau urutkan sesuai kelayakan agar dosen mudah meninjau.
    final eligibleItems =
        evaluated.where((e) => e.eval.recommendedApprove).map((e) => e.item).toList();
    final manualCount = evaluated.length - eligibleItems.length;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
              child: Text(
                'Verifikasi Dispensasi (${_items.length})',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ),
            if (_items.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _summaryChip(
                      '${eligibleItems.length} Layak Disetujui',
                      AppColors.badgeGreen,
                      const Color(0xFFF0FDF4),
                    ),
                    _summaryChip(
                      '$manualCount Perlu Cek Manual',
                      AppColors.badgeOrange,
                      const Color(0xFFFFF7ED),
                    ),
                  ],
                ),
              ),
              if (eligibleItems.isNotEmpty && widget.onBatchApprove != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: SizedBox(
                    width: double.infinity,
                    height: 42,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.badgeGreen,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _batchBusy ? null : () => _confirmBatchApprove(eligibleItems),
                      icon: _batchBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.done_all_rounded, size: 18, color: Colors.white),
                      label: Text(
                        'Setujui Semua yang Layak (${eligibleItems.length})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            if (_successMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  _successMessage!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.badgeGreen,
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(_error!, style: const TextStyle(fontSize: 12, color: AppColors.badgeRed)),
              ),
            Flexible(
              child: _items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Tidak ada pengajuan yang menunggu keputusan.',
                        style: TextStyle(fontSize: 13, color: AppColors.textGrey),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      itemCount: evaluated.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 12),
                      itemBuilder: (context, i) => _buildItem(evaluated[i].item, evaluated[i].eval),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryChip(String label, Color color, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _buildItem(DispensationEntity d, DispensationEvaluation eval) {
    final busy = _busyId == d.id || _batchBusy;
    final docPath = d.documentPath;
    final recommended = eval.recommendedApprove;
    final recColor = recommended ? AppColors.badgeGreen : AppColors.badgeOrange;
    final recBg = recommended ? const Color(0xFFF0FDF4) : const Color(0xFFFFF7ED);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: recommended
              ? AppColors.badgeGreen.withValues(alpha: 0.45)
              : AppColors.badgeOrange.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.studentName ?? 'Mahasiswa',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: d.type == 'sakit' ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  d.typeLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: d.type == 'sakit' ? AppColors.badgeRed : AppColors.badgeOrange,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: recBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  recommended ? Icons.verified_rounded : Icons.warning_amber_rounded,
                  size: 13,
                  color: recColor,
                ),
                const SizedBox(width: 5),
                Text(
                  recommended
                      ? 'LAYAK DISETUJUI • ${eval.score}%'
                      : 'PERLU CEK MANUAL • ${eval.score}%',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: recColor),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'NIM ${d.studentNim ?? '-'} • ${d.courseCode} ${d.courseName}',
            style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
          ),
          const SizedBox(height: 2),
          Text(
            'Tidak hadir: ${_formatDate(d.absenceDate)}',
            style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
          ),
          const SizedBox(height: 8),
          Text(d.reason, style: const TextStyle(fontSize: 12, color: AppColors.textDark)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final c in eval.checks)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          c.passed ? Icons.check_circle_rounded : Icons.info_rounded,
                          size: 13,
                          color: c.passed ? AppColors.badgeGreen : AppColors.badgeOrange,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            c.detail,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: c.passed ? AppColors.textDark : AppColors.badgeOrange,
                              fontWeight: c.passed ? FontWeight.normal : FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (docPath != null) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
              onPressed: () => _showDocument(docPath),
              icon: const Icon(Icons.image_search_rounded, size: 16),
              label: const Text('Lihat lampiran', style: TextStyle(fontSize: 12)),
            ),
          ],
          const SizedBox(height: 6),
          TextField(
            controller: _noteFor(d.id),
            decoration: InputDecoration(
              hintText: 'Catatan untuk mahasiswa (opsional)',
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.badgeRed),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: busy ? null : () => _review(d, false),
                  child: const Text('Tolak', style: TextStyle(color: AppColors.badgeRed)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.badgeGreen,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: busy ? null : () => _review(d, true),
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Setujui', style: TextStyle(color: Colors.white)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
