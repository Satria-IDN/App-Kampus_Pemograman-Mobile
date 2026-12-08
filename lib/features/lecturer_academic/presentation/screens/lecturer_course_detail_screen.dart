import 'package:flutter/material.dart';
import '../../../../core/constants/session_types.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/simple_charts.dart';
import '../../../grades/data/repositories/grade_repository_impl.dart';
import '../../../grades/data/services/grade_excel_exporter.dart';
import '../../../grades/domain/entities/grade_entities.dart';
import '../../../grades/domain/usecases/grade_usecases.dart';
import '../../../session_roster/data/repositories/session_roster_repository_impl.dart';
import '../../../session_roster/domain/usecases/get_session_roster.dart';
import '../../../session_roster/presentation/widgets/session_roster_sheet.dart';
import '../../data/repositories/lecturer_academic_repository_impl.dart';
import '../../domain/entities/lecturer_academic_entities.dart';
import '../../domain/usecases/update_session_topic.dart';

/// Rincian dan grafik satu mata kuliah untuk dosen: kehadiran per pertemuan,
/// sebaran nilai kelas, serta rincian tiap pertemuan lengkap dengan materinya.
class LecturerCourseDetailScreen extends StatefulWidget {
  final String courseId;
  final String courseCode;
  final String courseName;
  final List<LecturerSessionRecord> sessions;

  const LecturerCourseDetailScreen({
    super.key,
    required this.courseId,
    required this.courseCode,
    required this.courseName,
    required this.sessions,
  });

  @override
  State<LecturerCourseDetailScreen> createState() => _LecturerCourseDetailScreenState();
}

class _LecturerCourseDetailScreenState extends State<LecturerCourseDetailScreen> {
  final LecturerAcademicRepositoryImpl _academicRepo = LecturerAcademicRepositoryImpl();
  late final UpdateSessionTopic _updateTopic = UpdateSessionTopic(_academicRepo);
  late final GetSessionRoster _getRoster = GetSessionRoster(SessionRosterRepositoryImpl());
  late final GetCourseGradeSheet _getSheet = GetCourseGradeSheet(GradeRepositoryImpl());

  late final List<LecturerSessionRecord> _sessions = List.of(widget.sessions);
  CourseGradeSheet? _sheet;
  bool _gradeLoading = true;
  bool _gradeFailed = false;
  bool _exportingExcel = false;

  static const List<String> _shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  @override
  void initState() {
    super.initState();
    _loadGrades();
  }

  Future<void> _loadGrades() async {
    try {
      final sheet = await _getSheet(widget.courseId, widget.courseName);
      if (!mounted) return;
      setState(() {
        _sheet = sheet;
        _gradeLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _gradeFailed = true;
        _gradeLoading = false;
      });
    }
  }

  Future<void> _exportGradesExcel() async {
    final sheet = _sheet;
    if (sheet == null || sheet.students.isEmpty || _exportingExcel) return;

    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;

    setState(() => _exportingExcel = true);
    try {
      final result = await GradeExcelExporter.exportCourseGrades(
        courseCode: widget.courseCode,
        sheet: sheet,
        shareOrigin: origin,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeGreen,
          content: Text('Laporan Excel siap dibagikan: ${result.fileName}'),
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
      if (mounted) setState(() => _exportingExcel = false);
    }
  }

  String _formatDate(DateTime? t) {
    if (t == null) return '-';
    return '${t.day.toString().padLeft(2, '0')} ${_shortMonths[t.month - 1]} ${t.year}';
  }

  /// Pertemuan reguler yang terlaksana, urut dari pertemuan pertama.
  List<LecturerSessionRecord> get _regularHeld {
    final list = _sessions.where((s) => !s.isEvent && s.wasHeld && s.meetingNumber > 0).toList();
    list.sort((a, b) => a.meetingNumber.compareTo(b.meetingNumber));
    return list;
  }

  String _recap(LecturerSessionRecord s) {
    if (s.isActive) return '${s.present} hadir (sesi berlangsung)';
    if (!s.wasHeld) return 'Tidak ada yang hadir (tidak dihitung sebagai pertemuan)';
    if (s.isEvent) {
      return '${s.present} hadir, ${s.excused} izin, ${s.notAttended} tidak hadir (bukan alpa)';
    }
    return '${s.present} hadir, ${s.excused} izin, ${s.alpa} alpa';
  }

  Future<void> _openRoster(LecturerSessionRecord s) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SessionRosterSheet(
        title: s.listTitle,
        load: () => _getRoster(s.sessionId),
      ),
    );
  }

  // Controller dialog sengaja tidak di-dispose: dialog masih beranimasi saat Future selesai.
  Future<void> _editTopic(LecturerSessionRecord s) async {
    final controller = TextEditingController(text: s.topic ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Materi pertemuan'),
        content: TextField(
          controller: controller,
          maxLength: 200,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Contoh: Pengenalan Flutter dan widget dasar'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Simpan')),
        ],
      ),
    );
    if (result == null || !mounted) return; // dibatalkan atau layar sudah ditutup

    final messenger = ScaffoldMessenger.of(context);
    try {
      await _updateTopic(s.sessionId, result);
      if (!mounted) return;
      final clean = result.trim();
      setState(() {
        final i = _sessions.indexWhere((e) => e.sessionId == s.sessionId);
        if (i >= 0) _sessions[i] = _sessions[i].withTopic(clean.isEmpty ? null : clean);
      });
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: AppColors.badgeRed,
        content: Text('$e. Pastikan SQL topik_pertemuan.sql sudah dijalankan.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final regular = _regularHeld;
    final closedRegular = regular.where((s) => !s.isActive && s.enrolled > 0).toList();
    final avgAttendance = closedRegular.isEmpty
        ? null
        : closedRegular.map((s) => s.present * 100 / s.enrolled).reduce((a, b) => a + b) /
            closedRegular.length;
    final eventCount = _sessions.where((s) => s.isEvent && s.wasHeld).length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        title: Text(
          'Rincian ${widget.courseCode}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Text(
            widget.courseName,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _summaryItem('${regular.length}', 'Pertemuan'),
                _summaryItem(avgAttendance == null ? '-' : '${avgAttendance.toStringAsFixed(0)}%', 'Rata-rata hadir'),
                _summaryItem('$eventCount', 'Event'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Kehadiran per pertemuan',
            child: regular.isEmpty
                ? const Text('Belum ada pertemuan reguler yang terlaksana.',
                    style: TextStyle(fontSize: 12, color: AppColors.textGrey))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StackedBarChart(
                        maxValue: regular.map((s) => s.enrolled).fold<int>(1, (a, b) => b > a ? b : a).toDouble(),
                        groups: regular
                            .map((s) => BarGroup(
                                  label: 'P${s.meetingNumber}',
                                  topLabel: '${s.present}',
                                  segments: [
                                    BarSegment(s.present.toDouble(), AppColors.badgeGreen),
                                    BarSegment(s.excused.toDouble(), AppColors.badgeOrange),
                                    BarSegment(s.alpa.toDouble(), AppColors.badgeRed),
                                  ],
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                      const ChartLegend(items: [
                        LegendItem(AppColors.badgeGreen, 'Hadir'),
                        LegendItem(AppColors.badgeOrange, 'Izin / sakit'),
                        LegendItem(AppColors.badgeRed, 'Alpa'),
                      ]),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Nilai kelas',
            trailing: (_sheet != null && _sheet!.students.isNotEmpty)
                ? TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.badgeGreen,
                      backgroundColor: AppColors.badgeGreen.withValues(alpha: 0.10),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _exportingExcel ? null : _exportGradesExcel,
                    icon: _exportingExcel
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
                  )
                : null,
            child: _buildGradeCharts(),
          ),
          const SizedBox(height: 14),
          const Text(
            'Rincian per pertemuan',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
          ),
          const SizedBox(height: 2),
          const Text(
            'Ketuk kartu untuk melihat siapa yang hadir dan tidak hadir.',
            style: TextStyle(fontSize: 11, color: AppColors.textGrey),
          ),
          const SizedBox(height: 8),
          if (_sessions.isEmpty)
            const Text('Belum ada sesi pada mata kuliah ini.',
                style: TextStyle(fontSize: 12, color: AppColors.textGrey))
          else
            ..._sessions.expand((s) => [_buildSessionCard(s), const SizedBox(height: 10)]),
        ],
      ),
    );
  }

  Widget _buildGradeCharts() {
    if (_gradeLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final sheet = _sheet;
    if (_gradeFailed || sheet == null) {
      return const Text(
        'Data nilai belum tersedia. Jalankan SQL nilai.sql dan bobot_nilai.sql.',
        style: TextStyle(fontSize: 12, color: AppColors.textGrey),
      );
    }
    if (sheet.completeCount == 0) {
      return const Text(
        'Belum ada nilai yang lengkap. Isi nilai lewat kartu Nilai Mahasiswa di Beranda.',
        style: TextStyle(fontSize: 12, color: AppColors.textGrey),
      );
    }

    final averages = sheet.componentAverages;
    final w = sheet.weights;
    final used = <String, double>{'Tugas': w.tugas, 'Kuis': w.kuis, 'UTS': w.uts, 'UAS': w.uas};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Sebaran nilai huruf',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark)),
        const SizedBox(height: 8),
        DonutChart(
          size: 112,
          centerText: '${sheet.completeCount}\ndinilai',
          slices: GradeCalculator.letters
              .map((l) => PieSlice(l, (sheet.distribution[l] ?? 0).toDouble(), gradeLetterColors[l]!))
              .toList(),
        ),
        if (sheet.averageFinal != null) ...[
          const SizedBox(height: 4),
          Text('Rata-rata nilai akhir: ${sheet.averageFinal!.toStringAsFixed(1)}',
              style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
        ],
        const SizedBox(height: 14),
        const Text('Rata-rata per komponen',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark)),
        const SizedBox(height: 8),
        StackedBarChart(
          maxValue: 100,
          barWidth: 34,
          groups: averages.entries
              .where((e) => (used[e.key] ?? 0) > 0)
              .map((e) => BarGroup(
                    label: e.key,
                    topLabel: e.value == null ? '-' : e.value!.toStringAsFixed(0),
                    segments: [BarSegment(e.value ?? 0, AppColors.primary)],
                  ))
              .toList(),
        ),
      ],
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

  Widget _sectionCard({required String title, Widget? trailing, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildSessionCard(LecturerSessionRecord s) {
    final typeSuffix = s.isEvent ? ' • ${SessionTypes.label(s.sessionType)}' : '';
    final topic = s.topic;

    return GestureDetector(
      onTap: () => _openRoster(s),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.listTitle,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 2),
            Text(
              '${_formatDate(s.startedAt)} • ${s.roomName ?? '-'}$typeSuffix',
              style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
            const SizedBox(height: 4),
            Text(_recap(s), style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    topic == null ? 'Materi belum diisi' : 'Materi: $topic',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: topic == null ? AppColors.badgeOrange : AppColors.textDark,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Isi / ubah materi',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_note_rounded, size: 22, color: AppColors.primary),
                  onPressed: () => _editTopic(s),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
