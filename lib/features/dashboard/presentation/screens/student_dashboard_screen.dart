import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../../core/services/background_sync.dart';
import '../../../../core/services/device_identity_service.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/services/offline_cache_service.dart';
import '../../../../core/services/session_service.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../../../core/widgets/dashboard_back_guard.dart';
import '../../../../core/widgets/logout_dialog.dart';
import '../../../../core/widgets/simple_charts.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../../core/services/geofence_service.dart';
import '../../../../core/services/qr_token_service.dart';
import '../../../../core/services/class_session_service.dart';
import 'dart:convert';
import '../../../../core/services/attendance_service.dart';
import '../../../../core/constants/session_types.dart';
import '../../../../core/widgets/session_type_filter_bar.dart';
import '../../../courses/presentation/widgets/student_krs_sheet.dart';
import '../../../dispensations/data/repositories/dispensation_repository_impl.dart';
import '../../../grades/data/repositories/grade_repository_impl.dart';
import '../../../grades/domain/entities/grade_entities.dart';
import '../../../grades/domain/usecases/grade_usecases.dart';
import '../../../grades/presentation/widgets/my_grades_section.dart';
import '../../../dispensations/domain/entities/dispensation_entity.dart';
import '../../../dispensations/domain/usecases/dispensation_usecases.dart';
import '../../../dispensations/presentation/widgets/dispensation_form_sheet.dart';
import '../../../student_academic/data/repositories/student_academic_repository_impl.dart';
import '../../../student_academic/domain/entities/student_academic_entities.dart';
import '../../../student_academic/domain/usecases/get_student_overview.dart';


class StudentDashboardScreen extends StatefulWidget {
  final UserModel? user;
  const StudentDashboardScreen({super.key, this.user});

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  int _currentNavIndex = 0; // 0: Beranda, 1: Jadwal, 2: Riwayat, 3: Profil
  late int _selectedWeekday = DateTime.now().weekday; // 1 = Senin ... 7 = Minggu
  String _historyFilter = 'semua'; // filter kategori sesi di Riwayat

  final DispensationRepositoryImpl _dispensationRepo = DispensationRepositoryImpl();
  late final SubmitDispensation _submitDispensation = SubmitDispensation(_dispensationRepo);

  final GradeRepositoryImpl _gradeRepo = GradeRepositoryImpl();
  late final GetMyGrades _getMyGrades = GetMyGrades(_gradeRepo);
  List<MyCourseGrade> _grades = [];

  final StudentAcademicRepositoryImpl _academicRepo = StudentAcademicRepositoryImpl();
  late final GetStudentOverview _getOverview = GetStudentOverview(_academicRepo);
  StudentOverview? _overview;
  bool _isLoadingOverview = true;
  String? _overviewError;
  bool _isOffline = false; // true bila data yang tampil berasal dari cache luring (FR-14)
  bool? _isKrsLocked; // null = belum dimuat, false = KRS belum dikunci (absen kelas belum aktif)
  int _reminderLeadMinutes = LocalNotificationService.reminderLeadMinutes;

  @override
  void initState() {
    super.initState();
    _loadReminderLeadMinutes();
    _loadOverview();
  }

  Future<void> _loadReminderLeadMinutes() async {
    final lead = await LocalNotificationService.instance.getReminderLeadMinutes();
    if (!mounted) return;
    setState(() => _reminderLeadMinutes = lead);
  }

  Future<void> _changeReminderLeadMinutes(int minutes) async {
    if (minutes == _reminderLeadMinutes) return;
    setState(() => _reminderLeadMinutes = minutes);
    await LocalNotificationService.instance.setReminderLeadMinutes(minutes);
    final o = _overview;
    if (o != null) {
      await LocalNotificationService.instance.syncStudent(o);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeGreen,
          content: Text(
            'Pengingat kuliah diatur ke ${LocalNotificationService.formatLeadMinutes(minutes)} sebelumnya.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final studentName = widget.user?.name ?? 'Mahasiswa';
    final studentNim = widget.user?.identifierId ?? '-';

    return DashboardBackGuard(
      currentTabIndex: _currentNavIndex,
      onGoHome: () => setState(() => _currentNavIndex = 0),
      child: Scaffold(
      backgroundColor: AppColors.background,
      // FAB Tengah Aktif: Membuka Modal Dual-Guard Scanner
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: FloatingActionButton(
        elevation: 4,
        backgroundColor: AppColors.primary,
        shape: const CircleBorder(),
        onPressed: () => _showDualGuardScannerModal(context),
        child: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 28),
      ),
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        color: Colors.white,
        elevation: 12,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(icon: Icons.home_filled, label: 'Beranda', index: 0),
              _buildNavItem(icon: Icons.calendar_month_outlined, label: 'Jadwal', index: 1),
              const SizedBox(width: 48), // Ruang lekukan FAB
              _buildNavItem(icon: Icons.history_rounded, label: 'Riwayat', index: 2),
              _buildNavItem(icon: Icons.person_outline_rounded, label: 'Profil', index: 3),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: IndexedStack(
          index: _currentNavIndex,
          children: [
            _buildTabBeranda(studentName, studentNim),
            _buildTabJadwal(),
            _buildTabRiwayat(),
            _buildTabProfil(studentName, studentNim),
          ],
        ),
      ),
    ),
    );
  }

  // ==========================================
  // TAB 0: BERANDA
  // ==========================================
  // ==========================================
  // DATA AKADEMIK (jadwal, riwayat, kuota alpa) dari Supabase
  // ==========================================
  Future<void> _loadOverview() async {
    final studentId = widget.user?.id;
    if (studentId == null) {
      setState(() {
        _isLoadingOverview = false;
        _overviewError = 'Data login tidak ditemukan. Silakan login ulang.';
      });
      return;
    }

    setState(() {
      _isLoadingOverview = _overview == null;
      _overviewError = null;
    });

    try {
      final results = await Future.wait([
        _getOverview(studentId),
        AttendanceService.isStudentKrsLocked(studentId).catchError((_) => true),
      ]);
      final data = results[0] as StudentOverview;
      final krsLocked = results[1] as bool;
      if (!mounted) return;
      setState(() {
        _overview = data;
        _isKrsLocked = krsLocked;
        _isLoadingOverview = false;
        _isOffline = false;
      });
      OfflineCacheService.saveSchedules(studentId, data.schedules);
      _loadGrades();
      // Selaraskan pengingat kuliah dan peringatan alpa dengan data terbaru,
      // lalu aktifkan pengecekan berkala di latar belakang (aplikasi boleh tertutup)
      LocalNotificationService.instance.syncStudent(data).then((_) => BackgroundSync.register());
    } catch (e) {
      if (!mounted) return;

      // Data lama masih tampil: cukup beri tahu bahwa pembaruan gagal.
      if (_overview != null) {
        setState(() {
          _isLoadingOverview = false;
          _isOffline = true;
        });
        return;
      }

      // Belum ada data: coba jadwal dari cache luring.
      final cachedSchedules = await OfflineCacheService.loadSchedules(studentId);
      if (!mounted) return;
      setState(() {
        _isLoadingOverview = false;
        if (cachedSchedules != null) {
          _overview = StudentOverview(
            courses: const [],
            schedules: cachedSchedules,
            activeSessions: const [],
            history: const [],
          );
          _isOffline = true;
        } else {
          _overviewError = ErrorMessageHelper.friendly(
            e,
            networkMessage: 'Tidak ada koneksi internet. Tarik layar ke bawah untuk memuat ulang.',
            fallback: 'Gagal memuat data akademik. Silakan coba lagi.',
          );
        }
      });
    }
  }

  Widget _offlineBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.badgeOrange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.badgeOrange),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Mode luring: menampilkan jadwal tersimpan. Tarik layar ke bawah untuk memuat ulang.',
              style: TextStyle(fontSize: 11, color: AppColors.textDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _krsUnlockedBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.badgeOrange.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.lock_open_rounded, size: 18, color: AppColors.badgeOrange),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'KRS Belum Dikunci',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Presensi kelas reguler belum aktif sebelum KRS dikunci. Simpan & kunci KRS terlebih dahulu untuk mengikuti presensi kelas.',
                  style: TextStyle(fontSize: 11, color: AppColors.textDark, height: 1.35),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.badgeOrange,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: const Size(0, 32),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _openStudentKrs,
                  icon: const Icon(Icons.lock_rounded, size: 14, color: Colors.white),
                  label: const Text(
                    'Buka & Kunci KRS',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showKrsLockRequiredDialog() async {
    if (!mounted) return;
    final openKrs = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.lock_clock_rounded, color: AppColors.badgeOrange, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'KRS Belum Dikunci',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: const Text(
          'Presensi kelas reguler hanya bisa dilakukan setelah KRS Anda dikunci.\n\n'
          'Silakan buka KRS Mandiri, pastikan mata kuliah Anda sudah benar, lalu tekan "Simpan & Kunci KRS".',
          style: TextStyle(fontSize: 12.5, color: AppColors.textDark, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Tutup', style: TextStyle(color: AppColors.textGrey)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.assignment_turned_in_rounded, size: 16, color: Colors.white),
            label: const Text(
              'Buka KRS Mandiri',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (openKrs == true && mounted) {
      await _openStudentKrs();
    }
  }

  static const List<String> _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  static const List<String> _shortMonthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  static const List<String> _fullDayNames = [
    'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
  ];

  String _semesterLabel() {
    final now = DateTime.now();
    if (now.month >= 8) return 'Semester Ganjil ${now.year}/${now.year + 1}';
    if (now.month == 1) return 'Semester Ganjil ${now.year - 1}/${now.year}';
    return 'Semester Genap ${now.year - 1}/${now.year}';
  }

  String _formatDateTime(DateTime? t) {
    if (t == null) return '-';
    final dd = t.day.toString().padLeft(2, '0');
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$dd ${_shortMonthNames[t.month - 1]} ${t.year} • $hh:$mm WIB';
  }

  Widget _tabScroll(List<Widget> children) {
    return RefreshIndicator(
      onRefresh: _loadOverview,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [if (_isOffline) _offlineBanner(), ...children],
        ),
      ),
    );
  }

  Widget _overviewPlaceholder() {
    if (_isLoadingOverview) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Text(
            'Gagal memuat data akademik.\n${_overviewError ?? ''}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.badgeRed),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _loadOverview, child: const Text('Coba lagi')),
        ],
      ),
    );
  }

  Widget _emptyCard(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Text(text, style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
    );
  }

  /// Status kartu jadwal. Tombol scan hanya aktif jika dosen sudah membuka sesi.
  ({String tag, Color color, bool canScan}) _scheduleStatus(ScheduleItem s, {required bool isToday}) {
    if (!isToday) {
      return (tag: 'Terjadwal', color: AppColors.textGrey, canScan: false);
    }
    if (s.activeSessionId != null) {
      return (tag: 'Sesi Aktif Sekarang', color: AppColors.badgeGreen, canScan: true);
    }
    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;
    if (nowMinutes < s.startMinutes) {
      return (tag: 'Mendatang', color: AppColors.textGrey, canScan: false);
    }
    if (nowMinutes > s.endMinutes) {
      return (tag: 'Selesai', color: AppColors.textGrey, canScan: false);
    }
    return (tag: 'Menunggu dosen membuka sesi', color: AppColors.badgeOrange, canScan: false);
  }

  Widget _scheduleCard(ScheduleItem s, {required bool isToday}) {
    final st = _scheduleStatus(s, isToday: isToday);
    return _buildJadwalItemCard(
      code: s.courseCode,
      title: s.courseName,
      time: '${s.startTime} - ${s.endTime} WIB',
      room: s.roomName ?? 'Ruangan belum diatur',
      lecturer: s.lecturerName ?? '',
      tag: st.tag,
      tagColor: st.color,
      canScan: st.canScan,
    );
  }

  Color _historyColor(String status) {
    switch (status) {
      case 'Hadir':
        return AppColors.badgeGreen;
      case 'Izin':
      case 'Sakit':
        return AppColors.badgeOrange;
      default:
        return AppColors.badgeRed;
    }
  }

  String _historyLabel(AttendanceRecord r) {
    if (r.status == 'Alpa') return 'Alpa (tidak presensi)';
    return r.status;
  }

  Widget _alpaCardFor(CourseAttendanceSummary c) {
    final Color color = c.alpa >= 2
        ? AppColors.badgeRed
        : (c.alpa == 1 ? AppColors.badgeOrange : AppColors.badgeGreen);
    final pct = c.percentage.toStringAsFixed(0);

    String note;
    if (c.isBlocked) {
      note = 'TERCEKAL: batas alpa tercapai. Segera hubungi dosen atau akademik.';
    } else if (c.alpa == 2) {
      note = 'BAHAYA: Sisa 1 kali alpa sebelum pencekalan ujian akhir!';
    } else if (c.alpa == 1) {
      note = 'Perhatian: Kuota tersisa 2 kali kehadiran alpa.';
    } else if (c.hasMeetings) {
      note = 'Aman: Tingkat kehadiran $pct%.';
    } else {
      note = 'Belum ada pertemuan tercatat.';
    }

    final detail = c.hasMeetings
        ? '${c.sks} SKS • $pct% hadir (${c.attended}/${c.totalMeetings})'
        : '${c.sks} SKS • belum ada pertemuan';

    final card = _buildAlpaCard(
      courseTitle: c.name,
      sks: detail,
      alpaCount: '${c.alpa} / ${CourseAttendanceSummary.maxAlpa} Alpa',
      statusNote: note,
      isCritical: c.isCritical,
      badgeColor: color,
    );

    if (c.timeline.isEmpty) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [card, const SizedBox(height: 6), _meetingStrip(c)],
    );
  }

  // Kehadiran per pertemuan: satu kotak berwarna untuk tiap pertemuan
  Widget _meetingStrip(CourseAttendanceSummary c) {
    Color colorFor(String status) {
      switch (status) {
        case 'Hadir':
          return AppColors.badgeGreen;
        case 'Izin':
        case 'Sakit':
          return AppColors.badgeOrange;
        default:
          return AppColors.badgeRed;
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Kehadiran per pertemuan',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: c.timeline.map((m) {
              final color = colorFor(m.status);
              final message = m.isEvent
                  ? '${m.title.isEmpty ? 'Event' : m.title}: ${m.status}'
                  : 'Pertemuan ${m.number}: ${m.status}';
              return Tooltip(
                message: message,
                child: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color),
                  ),
                  child: Text(
                    m.isEvent ? 'E' : '${m.number}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          const ChartLegend(items: [
            LegendItem(AppColors.badgeGreen, 'Hadir'),
            LegendItem(AppColors.badgeOrange, 'Izin / sakit'),
            LegendItem(AppColors.badgeRed, 'Alpa'),
            LegendItem(Color(0xFF94A3B8), 'E = event'),
          ]),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 0: BERANDA
  // ==========================================
  Widget _buildTabBeranda(String name, String nim) {
    final firstName = name.split(' ').first;
    final o = _overview;

    return _tabScroll([
      _buildAppHeader(name),
      const SizedBox(height: 14),
      Text(
        'Halo, $firstName 👋',
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.bold,
          color: AppColors.textDark,
          letterSpacing: -0.5,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        _semesterLabel(),
        style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 16),
      if (o == null) _overviewPlaceholder() else ..._berandaContent(o, name, nim),
    ]);
  }

  List<Widget> _berandaContent(StudentOverview o, String name, String nim) {
    final pct = o.overallPercentage;
    final ringValue = o.hasMeetings ? pct / 100 : 0.0;
    final ringText = o.hasMeetings ? '${pct.toStringAsFixed(0)}%' : '-';
    final sessionText = o.hasMeetings ? '${o.totalAttended}/${o.totalMeetings} Sesi Hadir' : 'Belum ada sesi';

    final worst = o.worstAlpa;
    final Color alpaColor = worst >= 2
        ? AppColors.badgeRed
        : (worst == 1 ? AppColors.badgeOrange : AppColors.badgeGreen);
    final String alpaStatus = worst >= 2 ? 'BAHAYA' : (worst == 1 ? 'Perhatian' : 'Aman');
    final String alpaText = 'Jatah Alpa : $alpaStatus ($worst/${CourseAttendanceSummary.maxAlpa})';

    final ipkText = widget.user?.ipk?.toStringAsFixed(2) ?? '-';

    // Jadwal hari ini + sesi aktif yang tidak ada di jadwal hari ini
    final today = DateTime.now().weekday;
    final todays = o.schedules.where((s) => s.dayOfWeek == today).toList();
    final todayCards = <Widget>[];
    for (final s in todays) {
      todayCards.add(_scheduleCard(s, isToday: true));
      todayCards.add(const SizedBox(height: 12));
    }
    final scheduledCodes = todays.map((s) => s.courseCode).toSet();
    for (final a in o.activeSessions) {
      if (a.isEvent || scheduledCodes.contains(a.courseCode)) continue;
      todayCards.add(_buildJadwalItemCard(
        code: a.courseCode,
        title: a.courseName,
        time: 'Sesi sedang berlangsung',
        room: a.roomName ?? '-',
        lecturer: '',
        tag: 'Sesi Aktif Sekarang',
        tagColor: AppColors.badgeGreen,
        canScan: true,
      ));
      todayCards.add(const SizedBox(height: 12));
    }
    if (todayCards.isEmpty) {
      todayCards.add(_emptyCard('Tidak ada kuliah terjadwal hari ini.'));
    }

    return [
      // Hero Card Akademik & Presensi
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'MAHASISWA AKTIF',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        name,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
                      ),
                      const SizedBox(height: 2),
                      const Text('Prodi Informatika (S1)', style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
                      const SizedBox(height: 2),
                      Text('NIM: $nim', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                    ],
                  ),
                ),
                Column(
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: ringValue,
                            strokeWidth: 6,
                            backgroundColor: const Color(0xFFF1F5F9),
                            color: AppColors.primary,
                          ),
                          Center(
                            child: Text(
                              ringText,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      sessionText,
                      style: const TextStyle(fontSize: 10, color: AppColors.textGrey, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 22, thickness: 1, color: Color(0xFFF1F5F9)),
            Row(
              children: [
                Icon(
                  worst >= 2 ? Icons.warning_amber_rounded : Icons.shield_outlined,
                  size: 16,
                  color: alpaColor,
                ),
                const SizedBox(width: 6),
                Text(
                  alpaText,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: alpaColor),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),

      if (_isKrsLocked == false) _krsUnlockedBanner(),

      // Banner sesi siap presensi (membedakan Event Workshop/Kuliah Tamu vs Sesi Reguler)
      if (o.activeSessions.isNotEmpty) ...[
        for (final a in o.activeSessions) ...[
          _buildActiveSessionBanner(a),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
      ] else
        const SizedBox(height: 4),

      // Grid 4 Aksi Cepat
      Row(
        children: [
          Expanded(
            child: _buildQuickActionCard(
              icon: Icons.qr_code_2_rounded,
              title: 'Presensi QR',
              subtitle: 'Buka Kamera',
              iconBg: const Color(0xFFEEF2FF),
              iconColor: AppColors.primary,
              onTap: () => _showDualGuardScannerModal(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildQuickActionCard(
              icon: Icons.calendar_today_rounded,
              title: 'Jadwal',
              subtitle: 'Lihat Kalender',
              iconBg: const Color(0xFFF0FDF4),
              iconColor: AppColors.badgeGreen,
              onTap: () => setState(() => _currentNavIndex = 1),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _buildQuickActionCard(
              icon: Icons.assignment_outlined,
              title: 'Izin / Sakit',
              subtitle: 'Ajukan ke Dosen',
              iconBg: const Color(0xFFFFF7ED),
              iconColor: AppColors.badgeOrange,
              onTap: () => _openDispensationForm(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildQuickActionCard(
              icon: Icons.military_tech_outlined,
              title: 'Nilai & SKS',
              subtitle: 'IPK $ipkText',
              iconBg: const Color(0xFFFAF5FF),
              iconColor: const Color(0xFF8B5CF6),
              onTap: () => setState(() => _currentNavIndex = 3),
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),

      // Jadwal Hari Ini
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: const [
              Icon(Icons.circle, color: AppColors.primary, size: 8),
              SizedBox(width: 6),
              Text('Jadwal Hari Ini', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
            ],
          ),
          TextButton(
            onPressed: () => setState(() => _currentNavIndex = 1),
            child: const Text('Semua Sesi', style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      const SizedBox(height: 6),
      ...todayCards,
      const SizedBox(height: 18),

      // Highlight Event Berbasis Mata Kuliah (Workshop & Kuliah Tamu)
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: const [
              Icon(Icons.circle, color: AppColors.badgeOrange, size: 8),
              SizedBox(width: 6),
              Text(
                'Event & Kegiatan Matkul',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ],
          ),
          TextButton(
            onPressed: () => setState(() {
              _historyFilter = 'workshop';
              _currentNavIndex = 2;
            }),
            child: const Text(
              'Riwayat Event',
              style: TextStyle(fontSize: 12, color: AppColors.badgeOrange, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      if (o.events.isEmpty)
        _emptyCard('Belum ada event Workshop atau Kuliah Tamu untuk mata kuliah Anda.')
      else ...[
        for (final ev in o.events.take(5)) ...[
          _buildCourseEventCard(ev),
          const SizedBox(height: 10),
        ],
      ],
      const SizedBox(height: 8),
    ];
  }

  Widget _buildActiveSessionBanner(ActiveSessionInfo a) {
    final isEvent = a.isEvent;
    final accent = isEvent ? AppColors.badgeOrange : AppColors.primary;
    final bg = isEvent ? const Color(0xFFFFF7ED) : const Color(0xFFF0F5FF);
    final border = isEvent ? const Color(0xFFFED7AA) : const Color(0xFFD6E4FF);
    final badgeText = SessionTypes.label(a.sessionType).toUpperCase();

    return InkWell(
      onTap: () => (!isEvent && _isKrsLocked == false)
          ? _showKrsLockRequiredDialog()
          : _showDualGuardScannerModal(context),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: Icon(
                isEvent ? Icons.event_available_rounded : Icons.access_time_filled_rounded,
                color: accent,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: accent),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          isEvent ? (a.eventTitle ?? a.courseName) : 'Sesi ${a.courseName} aktif',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isEvent
                        ? '${a.courseCode} • ${a.roomName ?? '-'} • Opsional (tidak dihitung alpa) • Ketuk untuk pindai QR'
                        : '${a.roomName ?? '-'} • Ketuk untuk pindai QR sekarang',
                    style: TextStyle(fontSize: 10, color: accent, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: accent),
          ],
        ),
      ),
    );
  }

  Widget _buildCourseEventCard(CourseEventItem ev) {
    final typeLabel = SessionTypes.label(ev.sessionType).toUpperCase();
    final Color statusColor = ev.isActive
        ? AppColors.badgeGreen
        : (ev.attended ? AppColors.primary : AppColors.textGrey);
    final String statusLabel = ev.isActive
        ? (ev.attended ? 'BERLANGSUNG • HADIR' : 'BERLANGSUNG')
        : (ev.attended ? 'DIIKUTI' : 'SELESAI • NETRAL');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ev.isActive ? AppColors.badgeOrange.withValues(alpha: 0.55) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.badgeOrange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  typeLabel,
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.badgeOrange),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            ev.title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
          ),
          const SizedBox(height: 3),
          Text(
            '${ev.courseCode} • ${ev.courseName}',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary),
          ),
          const SizedBox(height: 4),
          Text(
            '${ev.roomName ?? 'Ruangan'} • ${_formatDateTime(ev.time)}',
            style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
          ),
          if (ev.isActive && !ev.attended) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 38,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.badgeOrange,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _showDualGuardScannerModal(context),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white),
                label: const Text(
                  'Pindai QR Event',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // TAB 1: JADWAL MINGGUAN
  // ==========================================
  Future<void> _openStudentKrs() async {
    final studentId = widget.user?.id;
    if (studentId == null) return;

    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StudentKrsSheet(studentId: studentId),
    );

    if (message != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.badgeGreen, content: Text(message)),
      );
      await Future.wait([_loadOverview(), _loadGrades()]);
    }
  }

  Widget _buildTabJadwal() {
    final o = _overview;
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    const dayNames = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    final isToday = _selectedWeekday == now.weekday;

    final List<Widget> body = [];
    if (o == null) {
      body.add(_overviewPlaceholder());
    } else {
      final items = o.schedules.where((s) => s.dayOfWeek == _selectedWeekday).toList();
      if (items.isEmpty) {
        body.add(_emptyCard('Tidak ada kuliah pada hari ${_fullDayNames[_selectedWeekday - 1]}.'));
      } else {
        for (final s in items) {
          body.add(_scheduleCard(s, isToday: isToday));
          body.add(const SizedBox(height: 12));
        }
      }
    }

    return _tabScroll([
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Jadwal Kuliah', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textDark)),
              if (o != null)
                Text(
                  '${o.totalSks} SKS Aktif • ${o.courses.length} Mata Kuliah',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primary),
                ),
            ],
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _openStudentKrs,
            icon: const Icon(Icons.assignment_turned_in_rounded, size: 16, color: Colors.white),
            label: const Text(
              'KRS Mandiri',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (_isKrsLocked == false) _krsUnlockedBanner(),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_monthNames[now.month - 1]} ${now.year}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                7,
                (i) => _buildDayPill(dayNames[i], monday.add(Duration(days: i)).day, i + 1),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Text(
        isToday ? 'Perkuliahan Hari Ini' : 'Perkuliahan Hari ${_fullDayNames[_selectedWeekday - 1]}',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark),
      ),
      const SizedBox(height: 10),
      ...body,
      const SizedBox(height: 8),
    ]);
  }

  // ==========================================
  // TAB 2: RIWAYAT KEHADIRAN
  // ==========================================
  Widget _buildTabRiwayat() {
    final o = _overview;
    final List<Widget> body = [];
    if (o == null) {
      body.add(_overviewPlaceholder());
    } else {
      final records = _historyFilter == 'semua'
          ? o.history
          : o.history.where((r) => r.sessionType == _historyFilter).toList();

      if (records.isEmpty) {
        body.add(_emptyCard(_historyFilter == 'semua'
            ? 'Belum ada riwayat presensi.'
            : 'Belum ada riwayat untuk kategori ini.'));
      } else {
        for (final r in records) {
          final roomText = r.sessionType == 'reguler'
              ? (r.roomName ?? '-')
              : '${r.roomName ?? '-'} • ${SessionTypes.label(r.sessionType)}';
          body.add(_buildHistoryItem(
            r.courseName,
            _formatDateTime(r.time),
            roomText,
            _historyLabel(r),
            _historyColor(r.status),
          ));
          body.add(const SizedBox(height: 10));
        }
      }
    }

    return _tabScroll([
      const Text('Riwayat Presensi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textDark)),
      const SizedBox(height: 4),
      const Text('Log kehadiran terverifikasi QR dinamis & GPS', style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
      const SizedBox(height: 12),
      ..._dispensationSection(o),
      SessionTypeFilterBar(
        selected: _historyFilter,
        onChanged: (v) => setState(() => _historyFilter = v),
      ),
      const SizedBox(height: 14),
      ...body,
      const SizedBox(height: 10),
    ]);
  }

  // ==========================================
  // TAB 3: PROFIL & TOLERANSI ALPA
  // ==========================================
  Widget _buildTabProfil(String name, String nim) {
    final o = _overview;
    final ipkText = widget.user?.ipk?.toStringAsFixed(2) ?? '-';
    final sksText = '${widget.user?.sksTotal ?? 0} SKS';

    final List<Widget> alpaBody = [];
    if (o == null) {
      alpaBody.add(_overviewPlaceholder());
    } else if (o.courses.isEmpty) {
      alpaBody.add(_emptyCard('Belum ada mata kuliah (KRS) untuk akun ini.'));
    } else {
      for (final c in o.courses) {
        alpaBody.add(_alpaCardFor(c));
        alpaBody.add(const SizedBox(height: 10));
      }
    }

    return _tabScroll([
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 28,
              backgroundColor: Color(0xFFEDE9FE),
              child: Icon(Icons.person, color: AppColors.primary, size: 34),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Text('NIM: $nim', style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
                  const SizedBox(height: 2),
                  const Text('Fakultas Ilmu Komputer • Informatika', style: TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          _buildProfileStatBox('Mata Kuliah', '${o?.courses.length ?? 0}'),
          const SizedBox(width: 10),
          _buildProfileStatBox('IPK Kumulatif', ipkText),
          const SizedBox(width: 10),
          _buildProfileStatBox('Total SKS', sksText),
        ],
      ),
      if (_grades.isNotEmpty) ...[
        const SizedBox(height: 20),
        MyGradesSection(
          grades: _grades,
          studentName: name,
          nim: nim,
          ipk: ipkText,
          totalSks: sksText,
        ),
      ],
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: const [
          Text('Status & Batas Toleransi Alpa', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark)),
          Icon(Icons.info_outline, size: 16, color: AppColors.textGrey),
        ],
      ),
      const SizedBox(height: 6),
      const Text(
        'Maksimal toleransi alpa per matkul adalah 3 kali sebelum pencekalan UAS.',
        style: TextStyle(fontSize: 11, color: AppColors.textGrey),
      ),
      const SizedBox(height: 12),
      ...alpaBody,
      const SizedBox(height: 14),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pengingat & Notifikasi',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 4),
            Text(
              'Pengingat ${LocalNotificationService.formatLeadMinutes(_reminderLeadMinutes)} sebelum kuliah dan peringatan saat alpa mencapai 2 kali. Tetap berbunyi walau aplikasi ditutup.',
              style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
            const SizedBox(height: 10),
            const Text(
              'Ingatkan sebelum kuliah:',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textDark),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: LocalNotificationService.reminderLeadOptions.map((m) {
                final selected = _reminderLeadMinutes == m;
                return ChoiceChip(
                  label: Text(
                    LocalNotificationService.formatLeadMinutes(m),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : AppColors.textDark,
                    ),
                  ),
                  selected: selected,
                  selectedColor: AppColors.primary,
                  backgroundColor: const Color(0xFFF1F5F9),
                  side: BorderSide.none,
                  showCheckmark: false,
                  onSelected: (_) => _changeReminderLeadMinutes(m),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _testNotificationNow,
                  icon: const Icon(Icons.notifications_active_outlined, size: 16),
                  label: const Text('Uji sekarang', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: _testNotificationScheduled,
                  icon: const Icon(Icons.alarm_add_rounded, size: 16),
                  label: const Text('Uji dalam 1 menit', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: _testBackgroundSync,
                  icon: const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('Uji sinkron latar', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      SizedBox(
        width: double.infinity,
        height: 46,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppColors.badgeRed),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () async {
            final confirmed = await showLogoutConfirmDialog(
              context,
              title: 'Keluar dari Akun?',
              message:
                  'Pengingat kuliah otomatis dan cache jadwal luring di perangkat ini akan ikut dihapus. Yakin ingin keluar?',
            );
            if (!confirmed || !mounted) return;
            final navigator = Navigator.of(context);
            await BackgroundSync.cancel();
            await LocalNotificationService.instance.cancelAll();
            await SessionService.clearSession();
            navigator.pushReplacement(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            );
          },
          icon: const Icon(Icons.logout_rounded, color: AppColors.badgeRed, size: 18),
          label: const Text('Keluar dari Akun (Logout)', style: TextStyle(color: AppColors.badgeRed, fontWeight: FontWeight.bold)),
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }

  // Nilai dari dosen. Bila tabel nilai belum ada, bagian nilai cukup disembunyikan.
  Future<void> _loadGrades() async {
    final studentId = widget.user?.id;
    if (studentId == null) return;
    try {
      final data = await _getMyGrades(studentId);
      if (!mounted) return;
      setState(() => _grades = data);
    } catch (_) {}
  }

  // Keterangan saat pemindaian ditolak karena posisi terlalu jauh dari titik presensi
  Future<void> _showOutOfRangeNotice(GeofenceResult r, double radius) async {
    // Kegagalan bukan karena jarak (izin ditolak, GPS gagal, Mock GPS): pesan singkat saja
    if (r.distanceInMeters < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text(r.errorMessage ?? 'Presensi gagal diproses.'),
        ),
      );
      return;
    }

    final over = r.distanceInMeters - radius;
    final fmt = LocalNotificationService.formatDistance;

    // Notifikasi sistem, supaya keterangan tetap terbaca bila layar ditinggalkan
    LocalNotificationService.instance.showOutOfRange(distance: r.distanceInMeters, radius: radius);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.wrong_location_rounded, color: AppColors.badgeRed, size: 36),
        title: const Text('Di luar jangkauan presensi', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Jarak Anda dari titik kelas: ${fmt(r.distanceInMeters)}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Batas presensi: ${fmt(radius)}'),
            const SizedBox(height: 4),
            Text('Anda perlu mendekat sekitar ${fmt(over < 0 ? 0 : over)} lagi.',
                style: const TextStyle(color: AppColors.badgeRed)),
            if (r.accuracy > over && r.accuracy > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Akurasi GPS Anda sekitar ±${r.accuracy.toStringAsFixed(0)} m, cukup besar. '
                'Coba di dekat jendela atau ruang terbuka.',
                style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'Dekati ruang kelas, lalu pindai ulang QR yang sedang tampil.',
              style: TextStyle(fontSize: 12, color: AppColors.textGrey),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mengerti')),
        ],
      ),
    );
  }

  Future<void> _testNotificationNow() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await LocalNotificationService.instance.showTest();
    } catch (e) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.badgeRed, content: Text('$e')));
    }
  }

  Future<void> _testNotificationScheduled() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await LocalNotificationService.instance.scheduleTest(const Duration(minutes: 1));
      messenger.showSnackBar(const SnackBar(
        backgroundColor: AppColors.badgeGreen,
        content: Text('Terjadwal 1 menit lagi. Tutup aplikasi sepenuhnya untuk membuktikannya.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.badgeRed, content: Text('$e')));
    }
  }

  // Menjalankan pengecekan latar belakang sekali dalam ~10 detik, untuk membuktikan
  // pengecekan berjalan walau aplikasi sudah ditutup.
  Future<void> _testBackgroundSync() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await BackgroundSync.runOnce();
      messenger.showSnackBar(const SnackBar(
        backgroundColor: AppColors.badgeGreen,
        content: Text('Pengecekan berjalan sekitar 10 detik lagi. Tutup aplikasi sepenuhnya.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.badgeRed, content: Text('$e')));
    }
  }

  Widget _buildDayPill(String day, int date, int weekday) {
    final isSelected = _selectedWeekday == weekday;
    return InkWell(
      onTap: () => setState(() => _selectedWeekday = weekday),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(day, style: TextStyle(fontSize: 10, color: isSelected ? Colors.white70 : AppColors.textGrey)),
            const SizedBox(height: 4),
            Text('$date', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: isSelected ? Colors.white : AppColors.textDark)),
          ],
        ),
      ),
    );
  }

// ==========================================
  // MODAL BOTTOM SHEET: DUAL-GUARD SCANNER (GPS & Geofence Dinamis)
  // ==========================================
// ==========================================
  // MODAL BOTTOM SHEET: DUAL-GUARD SCANNER (Clean Architecture via GeofenceService)
  // ==========================================
  void _showDualGuardScannerModal(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);

    // 1. Delegasi pengecekan izin & GPS ke GeofenceService
    final permissionError = await GeofenceService.checkAndRequestPermission();
    if (permissionError != null) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text(permissionError),
        ),
      );
      return;
    }

    if (!context.mounted) return;

    bool isProcessingScan = false;

    // 2. Buka Scanner Kamera
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.88,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 14),

              // Header Scanner
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Dual-Guard Scanner', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFF065F46), borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: const [
                          Icon(Icons.gps_fixed, size: 12, color: AppColors.badgeGreen),
                          SizedBox(width: 4),
                          Text(
                            'GPS Siap',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.badgeGreen),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Kamera Pemindai Riil
              SizedBox(
                width: 260,
                height: 260,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: MobileScanner(
                    onDetect: (capture) async {
                      if (isProcessingScan) return;

                      final barcodes = capture.barcodes;
                      if (barcodes.isEmpty) return;

                      final code = barcodes.first.rawValue;
                      if (code == null) return;

                      isProcessingScan = true;

                      // A. Validasi cepat token QR. Payload aman (v2) hanya dicek masa berlakunya
                      //    di sini; token HMAC-nya diperiksa server (FR-15).
                      final isSecure = QrTokenService.isSecurePayload(code);
                      final isValidToken = isSecure
                          ? QrTokenService.isBlockFresh(code)
                          : QrTokenService.validateToken(code);

                      if (isValidToken) {
                        Navigator.pop(ctx); // Tutup scanner kamera

                        messenger.showSnackBar(
                          const SnackBar(
                            duration: Duration(seconds: 1),
                            content: Text('Memvalidasi geofence & mencatat presensi...'),
                          ),
                        );

                        try {
                          // B. Ekstrak session_id dari QR code
                          final payload = jsonDecode(code);
                          final sessionId = payload['session_id'] as String;

                          // C. Ambil ID mahasiswa aktif dari parameter / SessionService
                          final session = await SessionService.getSession();
                          final currentUserId = widget.user?.id ?? session['userId'];

                          if (currentUserId == null) {
                            if (!context.mounted) return;
                            messenger.showSnackBar(
                              const SnackBar(
                                backgroundColor: AppColors.badgeRed,
                                content: Text('Sesi login tidak valid. Silakan login kembali.'),
                              ),
                            );
                            return;
                          }

                          // D. Ambil konfigurasi lokasi & mode geofence sesi via ClassSessionService
                          final sessionData = await ClassSessionService.getSessionLocation(sessionId);
                          final String sessionType = SessionTypes.normalize(sessionData['session_type']?.toString());

                          // D2. Aturan akademik: kelas reguler wajib KRS sudah dikunci (event tetap boleh).
                          if (!SessionTypes.isEvent(sessionType)) {
                            final isLockedNow = await AttendanceService.isStudentKrsLocked(currentUserId);
                            if (mounted) {
                              setState(() => _isKrsLocked = isLockedNow);
                            }
                            if (!AttendanceService.isClassAttendanceAllowed(
                              sessionType: sessionType,
                              krsLocked: isLockedNow,
                            )) {
                              if (!context.mounted) return;
                              await _showKrsLockRequiredDialog();
                              return;
                            }
                          }

                          final bool requireGeofence =
                              sessionType == 'reguler' || sessionData['require_geofence'] != false;

                          GeofenceResult? geoResult;
                          if (requireGeofence) {
                            final double lecturerLat = (sessionData['target_lat'] as num).toDouble();
                            final double lecturerLng = (sessionData['target_lng'] as num).toDouble();
                            final double sessionRadius = ((sessionData['radius_meter'] ?? 50) as num).toDouble();

                            // E. Eksekusi validasi lokasi dinamis & mock detection via GeofenceService
                            geoResult = await GeofenceService.validateUserLocation(
                              targetLat: lecturerLat,
                              targetLng: lecturerLng,
                              radiusInMeters: sessionRadius,
                              bufferTolerance: 0.0, // batas tegas sesuai radius ruangan
                            );

                            if (!geoResult.isWithinRange) {
                              if (!context.mounted) return;
                              await _showOutOfRangeNotice(geoResult, sessionRadius);
                              return;
                            }
                          }

                          // F. Catat presensi ke database via RPC Stored Procedure.
                          //    QR v2: server memeriksa token HMAC dan (jika wajib geofence)
                          //    menghitung jarak sendiri.
                          final Map<String, dynamic> response;
                          final lat = geoResult?.latitude;
                          final lng = geoResult?.longitude;
                          final isMocked = geoResult?.isMocked ?? false;
                          final deviceHash = await DeviceIdentityService.getDeviceHash();
                          if (isSecure && (!requireGeofence || (lat != null && lng != null))) {
                            response = await AttendanceService.submitSecureAttendance(
                              sessionId: sessionId,
                              studentId: currentUserId,
                              timeBlock: (payload['time_block'] as num).toInt(),
                              token: payload['token'].toString(),
                              latitude: lat,
                              longitude: lng,
                              isMocked: isMocked,
                              sessionType: sessionType,
                              deviceHash: deviceHash,
                            );
                          } else {
                            response = await AttendanceService.submitAttendance(
                              sessionId: sessionId,
                              studentId: currentUserId,
                              distance: geoResult?.distanceInMeters ?? 0,
                              isMocked: isMocked,
                              sessionType: sessionType,
                              deviceHash: deviceHash,
                            );
                          }

                          if (!context.mounted) return;

                          if (response['success'] == true) {
                            _loadOverview(); // perbarui riwayat, persentase, dan kuota alpa
                            final suffix = requireGeofence && geoResult != null
                                ? ' (Jarak: ${geoResult.distanceInMeters.toStringAsFixed(1)}m)'
                                : ' (Event Bebas Jarak)';
                            messenger.showSnackBar(
                              SnackBar(
                                backgroundColor: AppColors.badgeGreen,
                                content: Text('${response['message']}$suffix'),
                              ),
                            );
                          } else {
                            messenger.showSnackBar(
                              SnackBar(
                                backgroundColor: AppColors.badgeRed,
                                content: Text(response['message'] ?? 'Presensi ditolak.'),
                              ),
                            );
                          }
                        } catch (e) {
                          if (!context.mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.badgeRed,
                              content: Text(
                                ErrorMessageHelper.friendly(
                                  e,
                                  networkMessage:
                                      'Tidak ada koneksi internet. Presensi gagal diproses.',
                                  fallback: 'Gagal memproses presensi. Silakan coba lagi.',
                                ),
                              ),
                            ),
                          );
                        }
                      } else {
                        messenger.showSnackBar(
                          const SnackBar(
                            backgroundColor: AppColors.badgeRed,
                            content: Text('QR Kadaluarsa atau Tidak Valid! Coba lagi.'),
                          ),
                        );
                        Future.delayed(const Duration(seconds: 2), () {
                          isProcessingScan = false;
                        });
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Kartu Status Panduan Mahasiswa
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(color: Color(0xFFEEF2FF), shape: BoxShape.circle),
                        child: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary, size: 28),
                      ),
                      const SizedBox(height: 8),
                      const Text('Arahkan ke QR Dosen', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                      const Text(
                        'Dual-Guard Protection: Dynamic QR + Radius Geofence Validasi',
                        style: TextStyle(fontSize: 11, color: AppColors.textGrey),
                        textAlign: TextAlign.center,
                      ),
                      const Spacer(),

                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal & Tutup Kamera', style: TextStyle(color: AppColors.textDark, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Pengajuan izin / sakit ke dosen pengampu (nyata, tersimpan di Supabase)
  Future<void> _openDispensationForm() async {
    final o = _overview;
    final studentId = widget.user?.id;
    if (o == null || studentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Data akademik belum termuat. Coba lagi sebentar.')),
      );
      return;
    }
    if (o.courses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada mata kuliah (KRS) untuk akun ini.')),
      );
      return;
    }

    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DispensationFormSheet(
        studentId: studentId,
        studentName: widget.user?.name,
        studentNim: widget.user?.identifierId,
        courses: o.courses
            .map((c) => DispensationCourseOption(id: c.courseId, label: '${c.code} - ${c.name}'))
            .toList(),
        onSubmit: _submitDispensation.call,
      ),
    );

    if (sent == true) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.badgeGreen,
          content: Text('Pengajuan terkirim ke dosen pengampu.'),
        ),
      );
      _loadOverview();
    }
  }

  List<Widget> _dispensationSection(StudentOverview? o) {
    if (o == null || o.dispensations.isEmpty) return const [];
    return [
      const Text(
        'Pengajuan Izin / Sakit',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
      ),
      const SizedBox(height: 8),
      ...o.dispensations.take(5).expand((d) => [_dispensationTile(d), const SizedBox(height: 8)]),
      const SizedBox(height: 8),
    ];
  }

  Widget _dispensationTile(DispensationEntity d) {
    final Color color = d.isApproved
        ? AppColors.badgeGreen
        : (d.isRejected ? AppColors.badgeRed : AppColors.badgeOrange);
    final date =
        '${d.absenceDate.day.toString().padLeft(2, '0')} ${_shortMonthNames[d.absenceDate.month - 1]} ${d.absenceDate.year}';
    final note = d.reviewerNote;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${d.courseCode} • ${d.typeLabel}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
                const SizedBox(height: 2),
                Text('Tidak hadir: $date', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('Catatan dosen: $note', style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              d.statusLabel,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // HELPER WIDGETS
  // ==========================================
  Widget _buildAppHeader(String name) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.school_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 8),
            const Text('CAMPUSPULSE\nBeranda', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textDark, height: 1.1)),
          ],
        ),
        Row(
          children: [
            // Lonceng kanan atas: buka ringkasan pengingat & peringatan alpa
            InkWell(
              onTap: _showNotificationsSheet,
              customBorder: const CircleBorder(),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Icon(Icons.notifications_none_rounded, color: AppColors.textDark, size: 20),
                  ),
                  if ((_overview?.worstAlpa ?? 0) >= 2 || (_overview?.activeSessions.isNotEmpty ?? false))
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(color: AppColors.badgeRed, shape: BoxShape.circle),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Foto profil kanan atas: ketuk untuk membuka tab Profil
            InkWell(
              onTap: () => setState(() => _currentNavIndex = 3),
              customBorder: const CircleBorder(),
              child: const CircleAvatar(
                radius: 17,
                backgroundColor: Color(0xFFE0E7FF),
                child: Icon(Icons.person, color: AppColors.primary, size: 20),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _showNotificationsSheet() {
    final o = _overview;
    final today = DateTime.now().weekday;
    final critical = o?.courses.where((c) => c.alpa >= 2).toList() ?? [];
    final active = o?.activeSessions ?? [];
    final todays = o?.schedules.where((s) => s.dayOfWeek == today).toList() ?? [];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Notifikasi & Pengingat',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
                const SizedBox(height: 12),
                if (active.isEmpty && critical.isEmpty && todays.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Tidak ada peringatan atau jadwal kuliah hari ini.',
                      style: TextStyle(fontSize: 13, color: AppColors.textGrey),
                    ),
                  ),
                for (final a in active)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: a.isEvent ? const Color(0xFFFFF7ED) : const Color(0xFFDCFCE7),
                      child: Icon(
                        a.isEvent ? Icons.event_available_rounded : Icons.qr_code_scanner_rounded,
                        color: a.isEvent ? AppColors.badgeOrange : AppColors.badgeGreen,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      a.isEvent
                          ? '${SessionTypes.label(a.sessionType)}: ${a.eventTitle ?? a.courseName}'
                          : 'Sesi aktif: ${a.courseName}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${a.roomName ?? 'Ruangan'} • Ketuk untuk pindai QR',
                      style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showDualGuardScannerModal(context);
                    },
                  ),
                for (final c in critical)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFEE2E2),
                      child: Icon(Icons.warning_amber_rounded, color: AppColors.badgeRed, size: 20),
                    ),
                    title: Text('Peringatan Alpa: ${c.name}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      c.isBlocked
                          ? 'Alpa ${c.alpa} kali — batas maksimal tercapai (tercekal UAS).'
                          : 'Alpa ${c.alpa} kali — sisa ${c.remainingAlpa} kali sebelum tercekal UAS.',
                      style: const TextStyle(fontSize: 11, color: AppColors.badgeRed),
                    ),
                  ),
                for (final s in todays)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFEDE9FE),
                      child: Icon(Icons.alarm_rounded, color: AppColors.primary, size: 20),
                    ),
                    title: Text('Pengingat: ${s.courseName}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${s.startTime}-${s.endTime} WIB • ${s.roomName ?? 'Ruangan belum diatur'} '
                      '(pengingat ${LocalNotificationService.formatLeadMinutes(_reminderLeadMinutes)} sebelumnya)',
                      style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({required IconData icon, required String label, required int index}) {
    final isSelected = _currentNavIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentNavIndex = index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: isSelected ? AppColors.primary : AppColors.textGrey),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(fontSize: 10, fontWeight: isSelected ? FontWeight.bold : FontWeight.w500, color: isSelected ? AppColors.primary : AppColors.textGrey)),
        ],
      ),
    );
  }

  Widget _buildJadwalItemCard({
    required String code,
    required String title,
    required String time,
    required String room,
    required String lecturer,
    required String tag,
    required Color tagColor,
    required bool canScan,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  tag,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: tagColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
          const SizedBox(height: 4),
          Text('$time • $room', style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
          if (lecturer.isNotEmpty)
            Text(lecturer, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
          if (canScan) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 38,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, elevation: 0),
                onPressed: () => _isKrsLocked == false
                    ? _showKrsLockRequiredDialog()
                    : _showDualGuardScannerModal(context),
                icon: const Icon(Icons.qr_code_scanner, size: 16, color: Colors.white),
                label: const Text('Scan Presensi Sekarang', style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistoryItem(String title, String time, String room, String status, Color statusColor) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
                const SizedBox(height: 2),
                Text(
                  '$time • $room',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(
              status,
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileStatBox(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primary)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
          ],
        ),
      ),
    );
  }

  Widget _buildAlpaCard({
    required String courseTitle,
    required String sks,
    required String alpaCount,
    required String statusNote,
    required bool isCritical,
    required Color badgeColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: isCritical ? Border.all(color: AppColors.badgeRed.withValues(alpha: 0.6), width: 1.2) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  courseTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                child: Text(alpaCount, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(sks, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
          const SizedBox(height: 6),
          Text(statusNote, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: badgeColor)),
        ],
      ),
    );
  }

  Widget _buildQuickActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color iconBg,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}