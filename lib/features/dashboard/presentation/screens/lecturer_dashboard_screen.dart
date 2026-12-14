import 'package:flutter/material.dart';
import '../../../../core/services/geofence_service.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/services/session_service.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/dashboard_back_guard.dart';
import '../../../../core/widgets/logout_dialog.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../../core/services/class_session_service.dart';
import 'lecturer_qr_projector_screen.dart';
import '../../../courses/domain/entities/course_entity.dart';
import '../../../../core/constants/session_types.dart';
import '../../../../core/widgets/session_type_filter_bar.dart';
import '../../../dispensations/data/repositories/dispensation_repository_impl.dart';
import '../../../grades/presentation/screens/lecturer_grades_screen.dart';
import '../../../lecturer_academic/presentation/screens/lecturer_course_detail_screen.dart';
import '../../../dispensations/domain/usecases/dispensation_usecases.dart';
import '../../../dispensations/presentation/widgets/dispensation_review_sheet.dart';
import '../../../lecturer_academic/data/repositories/lecturer_academic_repository_impl.dart';
import '../../../session_roster/data/repositories/session_roster_repository_impl.dart';
import '../../../session_roster/domain/usecases/get_session_roster.dart';
import '../../../session_roster/presentation/widgets/session_roster_sheet.dart';
import '../../../lecturer_academic/domain/entities/lecturer_academic_entities.dart';
import '../../../lecturer_academic/domain/usecases/get_lecturer_overview.dart';

class LecturerDashboardScreen extends StatefulWidget {
  final UserModel? user;
  const LecturerDashboardScreen({super.key, this.user});

  @override
  State<LecturerDashboardScreen> createState() => _LecturerDashboardScreenState();
}

class _LecturerDashboardScreenState extends State<LecturerDashboardScreen> {
  int _currentNavIndex = 0; // 0: Beranda, 1: Jadwal, 2: Riwayat, 3: Profil


  final LecturerAcademicRepositoryImpl _academicRepo = LecturerAcademicRepositoryImpl();
  late final GetLecturerOverview _getOverview = GetLecturerOverview(_academicRepo);
  LecturerOverview? _overview;
  bool _isLoadingOverview = true;
  String? _overviewError;
  String _historyFilter = 'semua'; // filter kategori sesi di Riwayat

  final DispensationRepositoryImpl _dispensationRepo = DispensationRepositoryImpl();
  late final ReviewDispensation _reviewDispensation = ReviewDispensation(_dispensationRepo);
  late final BatchReviewDispensations _batchReviewDispensations =
      BatchReviewDispensations(_dispensationRepo);
  late final GetDispensationDocumentUrl _getDocumentUrl = GetDispensationDocumentUrl(_dispensationRepo);

  late final GetSessionRoster _getRoster = GetSessionRoster(SessionRosterRepositoryImpl());

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: AppColors.badgeRed, content: Text(text)),
    );
  }

  // Sesi boleh dibuka mulai sekian menit sebelum jam mulai kuliah (sama dengan aturan di database)
  static const int _openLeadMinutes = 15;

  /// Status buka-sesi sebuah matkul:
  /// - Reguler: hanya pada hari dan jam kuliah sesuai jadwal, atau jika sesi aktif.
  /// - Workshop / Tamu: boleh dibuka kapan saja; jika [requireGeofence] aktif,
  ///   wajib ruangan sudah diatur admin; jika Bebas Jarak, bisa dibuka di mana saja.
  ({bool canOpen, String reason}) _courseOpenStatus(
    LecturerOverview o,
    CourseEntity c, {
    required String category,
    bool requireGeofence = true,
  }) {
    final needRoom = category == 'Reguler' || requireGeofence;
    if (needRoom && c.room == null) {
      return (canOpen: false, reason: 'Ruangan belum diatur admin');
    }

    final active = o.activeSessions.where((s) => s.courseId == c.id).firstOrNull;
    if (active != null) {
      final activeLabel = SessionTypes.label(active.sessionType);
      if (category == 'Reguler') {
        return (canOpen: true, reason: 'Sesi $activeLabel sedang aktif (ketuk untuk lanjutkan)');
      }
      return (
        canOpen: false,
        reason: 'Ada sesi $activeLabel aktif — akhiri dulu untuk buat event baru',
      );
    }

    // Event (workshop / kuliah tamu) boleh dibuka kapan saja oleh dosen pengampu
    if (category != 'Reguler') {
      final label = category == 'Tamu' ? 'Kuliah Tamu' : category;
      if (!requireGeofence) {
        return (canOpen: true, reason: '$label • Bebas jarak (luar kampus / online)');
      }
      return (canOpen: true, reason: '$label • Wajib di dalam radius ruangan (Dual-Guard)');
    }

    final slots = o.schedules.where((s) => s.course.id == c.id).toList();
    if (slots.isEmpty) {
      return (canOpen: false, reason: 'Jadwal belum diatur admin');
    }

    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;
    for (final s in slots) {
      if (s.dayOfWeek == now.weekday &&
          nowMinutes >= s.startMinutes - _openLeadMinutes &&
          nowMinutes <= s.endMinutes) {
        return (canOpen: true, reason: '${s.startTime} - ${s.endTime} WIB');
      }
    }

    final text = slots
        .map((s) => '${_fullDayNames[s.dayOfWeek - 1]} ${s.startTime}-${s.endTime}')
        .join(', ');
    return (canOpen: false, reason: 'Di luar jadwal ($text)');
  }

  // Sheet terpadu 1 pintu untuk memilih kategori (Reguler / Workshop / Kuliah Tamu),
  // judul event & mode lokasi (jika non-reguler), dan mata kuliah induk.
  Future<void> _openCoursePicker({String initialCategory = 'Reguler'}) async {
    final o = _overview;
    if (o == null) {
      _showMessage('Data perkuliahan belum termuat. Coba lagi sebentar.');
      return;
    }
    if (o.courses.isEmpty) {
      _showMessage('Belum ada mata kuliah yang diampu akun ini. Hubungi admin.');
      return;
    }

    final picked = await showModalBottomSheet<
        ({CourseEntity course, String category, String? eventTitle, bool requireGeofence})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _OpenSessionSheet(
        overview: o,
        initialCategory: initialCategory,
        statusResolver: (course, category, requireGeofence) => _courseOpenStatus(
          o,
          course,
          category: category,
          requireGeofence: requireGeofence,
        ),
      ),
    );

    if (picked == null || !mounted) return;
    await _startOrOpenClassSession(
      picked.course,
      sessionType: picked.category,
      eventTitle: picked.eventTitle,
      requireGeofence: picked.requireGeofence,
    );
  }

  // Membuat atau mengambil sesi kelas aktif via ClassSessionService
  Future<void> _startOrOpenClassSession(
    CourseEntity course, {
    String sessionType = 'Reguler',
    String? eventTitle,
    bool requireGeofence = true,
  }) async {
    final alreadyActive = _overview?.activeSessions.any((s) => s.courseId == course.id) ?? false;
    final effectiveGeo = sessionType == 'Reguler' ? true : requireGeofence;
    final room = course.room;

    if (!alreadyActive && effectiveGeo && room == null) {
      _showMessage(
        'Mata kuliah ${course.code} belum memiliki ruangan. Minta admin menetapkan titik GPS ruangannya.',
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      // Validasi GPS dosen saat membuka sesi baru bila mode Dual-Guard (requireGeofence) aktif
      if (!alreadyActive && effectiveGeo && room != null) {
        final geoResult = await GeofenceService.validateUserLocation(
          targetLat: room.lat,
          targetLng: room.lng,
          radiusInMeters: room.radiusMeter.toDouble(),
          bufferTolerance: 0.0,
        );

        if (!geoResult.isWithinRange) {
          if (!mounted) return;
          Navigator.pop(context); // Tutup dialog loading
          await _showLecturerOutOfRangeDialog(geoResult, room.name, room.radiusMeter.toDouble());
          return;
        }
      }

      final session = await ClassSessionService.getOrCreateActiveSession(
        lecturerId: widget.user?.id,
        course: course,
        sessionType: sessionType,
        eventTitle: sessionType == 'Reguler' ? null : eventTitle?.trim(),
        requireGeofence: effectiveGeo,
      );

      if (!mounted) return;
      Navigator.pop(context); // Tutup dialog loading

      // Masuk ke mode proyektor dengan data sesi riil
      final resolvedType = SessionTypes.normalize(session['session_type']?.toString());
      final resolvedGeo = resolvedType == 'reguler' || session['require_geofence'] != false;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LecturerQrProjectorScreen(
            sessionId: session['id'].toString(),
            courseName: (session['event_title'] ?? course.name).toString(),
            roomName: (session['room_name'] ?? course.room?.name ?? '-').toString(),
            sessionType: resolvedType,
            parentCourseName: resolvedType == 'reguler' ? null : course.name,
            requireGeofence: resolvedGeo,
            lecturerId: widget.user?.id,
          ),
        ),
      );
      if (mounted) _loadOverview();
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      _showMessage(
        ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Gagal membuka sesi.',
          fallback: 'Gagal membuka sesi. Silakan coba lagi.',
        ),
      );
    }
  }

  Future<void> _showLecturerOutOfRangeDialog(
    GeofenceResult geoResult,
    String roomName,
    double radius,
  ) async {
    if (geoResult.distanceInMeters < 0) {
      _showMessage(geoResult.errorMessage ?? 'Gagal memverifikasi lokasi GPS ruangan.');
      return;
    }

    final over = geoResult.distanceInMeters - radius;
    final overText = LocalNotificationService.formatDistance(over < 0 ? 0 : over);
    final distText = LocalNotificationService.formatDistance(geoResult.distanceInMeters);
    final limitText = LocalNotificationService.formatDistance(radius);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.location_off_rounded, color: AppColors.badgeRed),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Di Luar Radius Ruangan',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ),
          ],
        ),
        content: Text(
          'Untuk mencegah kecurangan, dosen harus berada di dalam radius $roomName saat membuka sesi.\n\n'
          '• Jarak Anda saat ini: $distText\n'
          '• Batas radius ruangan: $limitText\n'
          '• Perlu mendekat sekitar: $overText',
          style: const TextStyle(fontSize: 13, color: AppColors.textDark, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lecturerName = widget.user?.name ?? 'Dosen';
    final lecturerNidn = widget.user?.identifierId ?? '-';

    return DashboardBackGuard(
      currentTabIndex: _currentNavIndex,
      onGoHome: () => setState(() => _currentNavIndex = 0),
      child: Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: FloatingActionButton(
        elevation: 4,
        backgroundColor: AppColors.primary,
        shape: const CircleBorder(),
        onPressed: () => _openCoursePicker(),
        child: const Icon(Icons.qr_code_2_rounded, color: Colors.white, size: 28),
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
              const SizedBox(width: 48), // Lekukan FAB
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
            _buildTabBeranda(lecturerName, lecturerNidn),
            _buildTabJadwalMengajar(),
            _buildTabRiwayatMengajar(),
            _buildTabProfilDosen(lecturerName, lecturerNidn),
          ],
        ),
      ),
    ),
    );
  }

  // ==========================================
  // DATA DOSEN (jadwal, sesi, rekap) dari Supabase
  // ==========================================
  Future<void> _loadOverview() async {
    final lecturerId = widget.user?.id;
    if (lecturerId == null) {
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
      final data = await _getOverview(lecturerId);
      if (!mounted) return;
      setState(() {
        _overview = data;
        _isLoadingOverview = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingOverview = false;
        _overviewError = ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Tarik layar ke bawah untuk memuat ulang.',
          fallback: 'Gagal memuat data dosen. Silakan coba lagi.',
        );
      });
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

  String _todayLabel() {
    final now = DateTime.now();
    return '${_fullDayNames[now.weekday - 1]}, ${now.day} ${_monthNames[now.month - 1]} ${now.year}';
  }

  String _semesterLabel() {
    final now = DateTime.now();
    if (now.month >= 8) return 'Semester Ganjil ${now.year}/${now.year + 1}';
    if (now.month == 1) return 'Semester Ganjil ${now.year - 1}/${now.year}';
    return 'Semester Genap ${now.year - 1}/${now.year}';
  }

  String _formatDate(DateTime? t) {
    if (t == null) return '-';
    final dd = t.day.toString().padLeft(2, '0');
    return '$dd ${_shortMonthNames[t.month - 1]} ${t.year}';
  }

  Widget _tabScroll(List<Widget> children) {
    return RefreshIndicator(
      onRefresh: _loadOverview,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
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
            'Gagal memuat data perkuliahan.\n${_overviewError ?? ''}',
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

  // Memilih mata kuliah (langsung bila hanya satu)
  Future<CourseEntity?> _pickCourse(LecturerOverview o, String title) async {
    if (o.courses.length == 1) return o.courses.first;
    return showModalBottomSheet<CourseEntity>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: o.courses
                      .map((c) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('${c.code} • ${c.sks} SKS', style: const TextStyle(fontSize: 12)),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => Navigator.pop(ctx, c),
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Rincian dan grafik satu mata kuliah: kehadiran per pertemuan, nilai kelas, materi
  Future<void> _openCourseDetail(LecturerOverview o) async {
    if (o.courses.isEmpty) {
      _showMessage('Belum ada mata kuliah yang diampu akun ini. Hubungi admin.');
      return;
    }
    final selected = await _pickCourse(o, 'Rincian dan grafik untuk mata kuliah');
    if (selected == null || !mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LecturerCourseDetailScreen(
          courseId: selected.id,
          courseCode: selected.code,
          courseName: selected.name,
          sessions: o.sessions.where((s) => s.courseId == selected.id).toList(),
        ),
      ),
    );
    if (mounted) _loadOverview(); // materi pertemuan mungkin berubah
  }

  // Input nilai: pilih mata kuliah (bila lebih dari satu), lalu isi nilai seluruh peserta
  Future<void> _openGrades(LecturerOverview o) async {
    if (o.courses.isEmpty) {
      _showMessage('Belum ada mata kuliah yang diampu akun ini. Hubungi admin.');
      return;
    }

    final CourseEntity? selected = o.courses.length == 1
        ? o.courses.first
        : await showModalBottomSheet<CourseEntity>(
            context: context,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Input nilai untuk mata kuliah',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: o.courses
                            .map((c) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                  subtitle: Text('${c.code} • ${c.sks} SKS', style: const TextStyle(fontSize: 12)),
                                  trailing: const Icon(Icons.chevron_right_rounded),
                                  onTap: () => Navigator.pop(ctx, c),
                                ))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

    if (selected == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LecturerGradesScreen(
          courseId: selected.id,
          courseCode: selected.code,
          courseName: selected.name,
        ),
      ),
    );
  }

  // Daftar hadir satu sesi: siapa yang hadir, izin/sakit, dan tidak hadir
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

  // Dosen menyetujui / menolak pengajuan izin dan sakit mahasiswa
  Future<void> _openDispensationReview(LecturerOverview o) async {
    final lecturerId = widget.user?.id;
    if (lecturerId == null) {
      _showMessage('Data login tidak ditemukan. Silakan login ulang.');
      return;
    }

    final courseScheduleDays = <String, Set<int>>{};
    for (final s in o.schedules) {
      courseScheduleDays.putIfAbsent(s.course.id, () => <int>{}).add(s.dayOfWeek);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DispensationReviewSheet(
        items: o.pendingDispensations,
        courseScheduleDays: courseScheduleDays,
        priorApprovedCounts: o.approvedDispensationCounts,
        onReview: (id, approve, note) => _reviewDispensation(
          id: id,
          approve: approve,
          reviewerId: lecturerId,
          note: note,
        ),
        onBatchApprove: (ids, note) => _batchReviewDispensations(
          ids: ids,
          approve: true,
          reviewerId: lecturerId,
          note: note,
        ),
        getDocumentUrl: _getDocumentUrl.call,
      ),
    );

    if (mounted) _loadOverview();
  }

  // Kembali ke mode proyektor untuk sesi yang masih aktif
  Future<void> _resumeSession(LecturerSessionRecord s) async {
    final isFreeLocation = s.isEvent && (s.roomName ?? '').startsWith('Bebas Lokasi');
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LecturerQrProjectorScreen(
          sessionId: s.sessionId,
          courseName: s.displayTitle,
          roomName: s.roomName ?? '-',
          sessionType: s.sessionType,
          parentCourseName: s.isEvent ? s.courseName : null,
          requireGeofence: !isFreeLocation,
          lecturerId: widget.user?.id,
        ),
      ),
    );
    if (mounted) _loadOverview();
  }

  /// Status kartu jadwal. Tombol buka sesi hanya aktif pada hari dan jam kuliah
  /// (mulai 15 menit sebelum jam mulai sampai jam selesai).
  ({String text, Color color, bool canOpen}) _classStatus(LecturerScheduleItem s) {
    final now = DateTime.now();
    if (s.dayOfWeek != now.weekday) {
      return (text: 'Terjadwal', color: AppColors.textGrey, canOpen: false);
    }
    if (s.activeSessionId != null) {
      return (text: 'Sedang Aktif', color: AppColors.badgeGreen, canOpen: true);
    }
    final nowMinutes = now.hour * 60 + now.minute;
    if (nowMinutes < s.startMinutes - _openLeadMinutes) {
      return (text: 'Mulai ${s.startTime}', color: AppColors.primary, canOpen: false);
    }
    if (nowMinutes > s.endMinutes) {
      return (text: 'Selesai Hari Ini', color: AppColors.textGrey, canOpen: false);
    }
    return (text: 'Bisa Dibuka', color: AppColors.badgeGreen, canOpen: true);
  }

  Widget _scheduleTileFor(LecturerScheduleItem s) {
    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;

    String badgeText;
    String badgeSub = '${s.startTime} WIB';
    Color color;
    Color bg;
    IconData icon;

    if (s.dayOfWeek == now.weekday) {
      if (s.activeSessionId != null) {
        badgeText = 'Berlangsung';
        badgeSub = 'Sesi aktif';
        color = AppColors.badgeGreen;
        bg = const Color(0xFFDCFCE7);
        icon = Icons.play_circle_outline_rounded;
      } else if (nowMinutes > s.endMinutes) {
        badgeText = 'Selesai';
        color = AppColors.textGrey;
        bg = const Color(0xFFF1F5F9);
        icon = Icons.check_circle_outline_rounded;
      } else {
        badgeText = 'Hari ini';
        color = AppColors.primary;
        bg = const Color(0xFFEEF2FF);
        icon = Icons.access_time_rounded;
      }
    } else if (s.dayOfWeek < now.weekday) {
      badgeText = _fullDayNames[s.dayOfWeek - 1];
      color = AppColors.textGrey;
      bg = const Color(0xFFF1F5F9);
      icon = Icons.check_circle_outline_rounded;
    } else {
      badgeText = _fullDayNames[s.dayOfWeek - 1];
      color = AppColors.primary;
      bg = const Color(0xFFEEF2FF);
      icon = Icons.access_time_rounded;
    }

    return _buildScheduleTile(
      title: s.course.name,
      subtitle: '${s.course.code} • ${s.course.room?.name ?? 'Ruangan belum diatur'} • ${s.studentCount} mhs',
      badgeText: badgeText,
      badgeSubtext: badgeSub,
      badgeColor: color,
      badgeBg: bg,
      icon: icon,
      iconColor: color,
    );
  }

  // ==========================================
  // TAB 0: BERANDA DOSEN
  // ==========================================
  Widget _buildTabBeranda(String name, String nidn) {
    final o = _overview;
    final hasActive = o != null && o.activeSessions.isNotEmpty;

    return _tabScroll([
      _buildAppHeader(),
      const SizedBox(height: 14),

      // Tanggal & Status Badge Sesi
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_today_rounded, size: 13, color: AppColors.textGrey),
              const SizedBox(width: 6),
              Text(
                _todayLabel(),
                style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: hasActive ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.circle, color: hasActive ? AppColors.badgeGreen : AppColors.textGrey, size: 7),
                const SizedBox(width: 5),
                Text(
                  hasActive ? 'Sesi Aktif' : 'Tidak Ada Sesi Aktif',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: hasActive ? AppColors.badgeGreen : AppColors.textGrey,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),

      Text(
        'Halo, $name 👋',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textDark, letterSpacing: -0.5),
      ),
      const SizedBox(height: 2),
      Text(
        'NIDN: $nidn • Fakultas Ilmu Komputer',
        style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 16),
      if (o == null) _overviewPlaceholder() else ..._berandaContent(o),
    ]);
  }

  List<Widget> _berandaContent(LecturerOverview o) {
    final now = DateTime.now();
    final activeSessions = o.activeSessions;
    final focus = activeSessions.isNotEmpty ? activeSessions.first : null;

    var present = 0, excused = 0, alpa = 0;
    for (final s in o.sessionsOn(now)) {
      present += s.present;
      excused += s.excused;
      alpa += s.alpa;
    }

    // Daftar pekan ini: mulai hari ini ke depan, lalu hari yang sudah lewat
    final ordered = [
      ...o.schedules.where((s) => s.dayOfWeek >= now.weekday),
      ...o.schedules.where((s) => s.dayOfWeek < now.weekday),
    ];

    return [
      // Card Statistik Kehadiran Hari Ini
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 14, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('RINGKASAN HARI INI', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    '${o.totalStudents} Mahasiswa',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              activeSessions.isEmpty ? 'Belum Ada Kelas Aktif' : '${activeSessions.length} Kelas Aktif Mengajar',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _buildMetricTile(count: '$present', label: 'Hadir', sublabel: 'Hari ini', accentColor: AppColors.badgeGreen, bgColor: const Color(0xFFF0FDF4))),
                const SizedBox(width: 8),
                Expanded(child: _buildMetricTile(count: '$excused', label: 'Izin', sublabel: 'Izin & sakit', accentColor: AppColors.badgeOrange, bgColor: const Color(0xFFFFFBEB))),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildMetricTile(
                    count: '$alpa',
                    label: 'Alpa',
                    sublabel: 'Sesi selesai',
                    accentColor: alpa > 0 ? AppColors.badgeRed : AppColors.textGrey,
                    bgColor: const Color(0xFFF8FAFC),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),

      // Hero Card: Kontrol Sesi Presensi
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 10, offset: const Offset(0, 3)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  focus != null ? 'SESI YANG SEDANG BERLANGSUNG' : 'KONTROL SESI PRESENSI',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textGrey),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(8)),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sync_rounded, size: 12, color: AppColors.primary),
                      SizedBox(width: 4),
                      Text(
                        'Dynamic QR (30s)',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (focus != null && focus.sessionType != 'reguler')
                        ? const Color(0xFFFFF7ED)
                        : const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    (focus != null && focus.sessionType != 'reguler')
                        ? Icons.event_available_rounded
                        : Icons.menu_book_rounded,
                    color: (focus != null && focus.sessionType != 'reguler')
                        ? AppColors.badgeOrange
                        : AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        focus?.displayTitle ?? 'Belum ada sesi aktif',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        focus != null
                            ? '${focus.roomName ?? '-'} • ${SessionTypes.label(focus.sessionType)} • ${focus.present}/${focus.enrolled} hadir'
                            : 'Buka kelas reguler atau event (Workshop / Kuliah Tamu)',
                        style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Ruang & Geofence
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.location_on, color: AppColors.badgeGreen, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          focus != null ? (focus.roomName ?? '-') : 'Ruangan mengikuti mata kuliah',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          (focus != null &&
                                  focus.isEvent &&
                                  (focus.roomName ?? '').startsWith('Bebas Lokasi'))
                              ? 'Tanpa batas jarak GPS • tetap memakai QR dinamis 30 detik'
                              : 'Titik GPS & radius dikunci oleh admin',
                          style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Tombol utama: buka sesi baru atau lanjutkan sesi aktif
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  if (focus != null) {
                    _resumeSession(focus);
                  } else {
                    _openCoursePicker();
                  }
                },
                icon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 18),
                label: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      focus != null ? 'Lanjutkan Sesi' : 'Buka Sesi Presensi',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    Text(
                      focus != null
                          ? 'Kembali ke Mode Proyektor'
                          : 'Pilih Reguler, Workshop, atau Kuliah Tamu',
                      style: const TextStyle(fontSize: 9, color: Color(0xFFD6E4FF)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Tombol cepat Event (Workshop / Kuliah Tamu) — selalu tampil bahkan saat ada sesi aktif
            SizedBox(
              width: double.infinity,
              height: 42,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.badgeOrange,
                  side: const BorderSide(color: Color(0xFFFED7AA)),
                  backgroundColor: const Color(0xFFFFF7ED),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _openCoursePicker(initialCategory: 'Workshop'),
                icon: const Icon(Icons.event_available_rounded, size: 17),
                label: Text(
                  focus != null
                      ? 'Buka Event / Sesi Lain (Workshop • Tamu)'
                      : 'Buka Event (Workshop / Kuliah Tamu)',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),

      // Verifikasi Dispensasi (izin / sakit) mahasiswa
      InkWell(
        onTap: () => _openDispensationReview(o),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.assignment_turned_in_outlined, color: AppColors.badgeOrange, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Verifikasi Dispensasi', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                    const SizedBox(height: 2),
                    Text(
                      o.pendingDispensations.isEmpty
                          ? 'Tidak ada pengajuan yang menunggu'
                          : '${o.pendingDispensations.length} pengajuan izin / sakit menunggu keputusan',
                      style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
              if (o.pendingDispensations.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.badgeOrange, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    '${o.pendingDispensations.length}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // Input nilai mahasiswa
      InkWell(
        onTap: () => _openGrades(o),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.grading_rounded, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nilai Mahasiswa', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                    SizedBox(height: 2),
                    Text('Input nilai tugas, kuis, UTS, dan UAS', style: TextStyle(fontSize: 11, color: AppColors.textGrey)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // Rincian per pertemuan dan grafik kelas
      InkWell(
        onTap: () => _openCourseDetail(o),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.insights_rounded, color: AppColors.badgeGreen, size: 20),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rincian & Grafik Kelas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                    SizedBox(height: 2),
                    Text('Kehadiran per pertemuan, sebaran nilai, materi', style: TextStyle(fontSize: 11, color: AppColors.textGrey)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textGrey),
            ],
          ),
        ),
      ),
      const SizedBox(height: 20),

      // Daftar Perkuliahan Pekan Ini
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Daftar Perkuliahan Pekan Ini', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
          TextButton(
            onPressed: () => setState(() => _currentNavIndex = 1),
            child: const Text('Lihat Semua', style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      const SizedBox(height: 4),
      if (ordered.isEmpty)
        _emptyCard('Belum ada jadwal mengajar. Minta admin mengisi jadwal mata kuliah.')
      else
        ...ordered.take(4).expand((s) => [_scheduleTileFor(s), const SizedBox(height: 10)]),
      const SizedBox(height: 10),
    ];
  }

  // ==========================================
  // TAB 1: JADWAL & AGENDA MENGAJAR
  // ==========================================
  Widget _buildTabJadwalMengajar() {
    final o = _overview;
    final List<Widget> body = [];

    if (o == null) {
      body.add(_overviewPlaceholder());
    } else {
      for (final s in o.schedules) {
        final st = _classStatus(s);
        body.add(_buildLecturerClassCard(
          title: s.course.name,
          subtitle: '${s.course.code} • ${s.course.sks} SKS • ${s.studentCount} mhs',
          time: '${_fullDayNames[s.dayOfWeek - 1]}, ${s.startTime} - ${s.endTime} WIB',
          room: s.course.room?.name ?? 'Ruangan belum diatur',
          badgeText: st.text,
          badgeColor: st.color,
          canOpenSession: st.canOpen,
          onOpen: () => _startOrOpenClassSession(s.course),
        ));
        body.add(const SizedBox(height: 12));
      }

      // Matkul tanpa jadwal tidak bisa membuka sesi sampai admin mengisi jadwalnya
      final scheduledIds = o.schedules.map((s) => s.course.id).toSet();
      for (final c in o.courses.where((c) => !scheduledIds.contains(c.id))) {
        body.add(_buildLecturerClassCard(
          title: c.name,
          subtitle: '${c.code} • ${c.sks} SKS • ${o.studentCountByCourse[c.id] ?? 0} mhs',
          time: 'Jadwal belum diatur, hubungi admin',
          room: c.room?.name ?? 'Ruangan belum diatur',
          badgeText: 'Tanpa Jadwal',
          badgeColor: AppColors.badgeOrange,
          canOpenSession: false,
          onOpen: () => _startOrOpenClassSession(c),
        ));
        body.add(const SizedBox(height: 12));
      }

      if (body.isEmpty) {
        body.add(_emptyCard('Belum ada mata kuliah yang diampu akun ini. Hubungi admin.'));
      }
    }

    return _tabScroll([
      const Text('Jadwal Mengajar Pekan Ini', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textDark)),
      const SizedBox(height: 4),
      Text(
        o == null ? _semesterLabel() : '${_semesterLabel()} • Total ${o.totalSks} SKS Pengampu',
        style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
      ),
      const SizedBox(height: 16),
      ...body,
      const SizedBox(height: 8),
    ]);
  }

  // ==========================================
  // TAB 2: RIWAYAT SESI PRESENSI KELAS
  // ==========================================
  Widget _buildTabRiwayatMengajar() {
    final o = _overview;
    final List<Widget> body = [];

    if (o == null) {
      body.add(_overviewPlaceholder());
    } else {
      final sessions = _historyFilter == 'semua'
          ? o.sessions
          : o.sessions.where((s) => s.sessionType == _historyFilter).toList();

      if (sessions.isEmpty) {
        body.add(_emptyCard(_historyFilter == 'semua'
            ? 'Belum ada sesi perkuliahan.'
            : 'Belum ada sesi untuk kategori ini.'));
      } else {
        for (final s in sessions) {
          final typeSuffix =
              s.sessionType == 'reguler' ? '' : ' • ${SessionTypes.label(s.sessionType)}';
          final recap = s.isActive
              ? '${s.present} Hadir (sesi berlangsung)'
              : (!s.wasHeld
                  ? 'Tidak ada yang hadir (tidak dihitung sebagai pertemuan)'
                  : (s.isEvent
                      ? '${s.present} Hadir, ${s.excused} Izin, ${s.notAttended} tidak hadir (bukan alpa)'
                      : '${s.present} Hadir, ${s.excused} Izin, ${s.alpa} Alpa'));
          final pct = s.isActive
              ? 'Aktif'
              : (s.enrolled > 0 && s.wasHeld ? '${s.percentage.toStringAsFixed(0)}% Kehadiran' : '-');

          body.add(GestureDetector(
            onTap: () => _openRoster(s),
            child: _buildHistorySessionCard(
              s.listTitle,
              '${_formatDate(s.startedAt)} • ${s.roomName ?? '-'}$typeSuffix',
              recap,
              pct,
            ),
          ));
          body.add(const SizedBox(height: 10));
        }
      }
    }

    return _tabScroll([
      const Text('Riwayat Sesi Perkuliahan', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textDark)),
      const SizedBox(height: 4),
      const Text('Ketuk sesi untuk melihat siapa yang hadir dan tidak hadir', style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
      const SizedBox(height: 12),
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
  // TAB 3: PROFIL DOSEN & PENGATURAN
  // ==========================================
  Widget _buildTabProfilDosen(String name, String nidn) {
    final o = _overview;

    return _tabScroll([
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 28,
              backgroundColor: Color(0xFFEDE9FE),
              child: Icon(Icons.school_rounded, color: AppColors.primary, size: 34),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                  const SizedBox(height: 2),
                  Text('NIDN: $nidn', style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
                  const SizedBox(height: 2),
                  const Text('Fakultas Ilmu Komputer • Dosen Tetap', style: TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          _buildProfileStatBox('Total Kelas', '${o?.courses.length ?? 0} Kelas'),
          const SizedBox(width: 10),
          _buildProfileStatBox('Beban SKS', '${o?.totalSks ?? 0} SKS'),
          const SizedBox(width: 10),
          _buildProfileStatBox('Mahasiswa', '${o?.totalStudents ?? 0} Total'),
        ],
      ),
      const SizedBox(height: 20),
      const Text('Pengaturan & Integrasi Perkuliahan', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark)),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: const Column(
          children: [
            ListTile(
              leading: Icon(Icons.qr_code_2_rounded, color: AppColors.primary),
              title: Text('Rotasi Dynamic QR', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: Text('Token berganti otomatis setiap 30 detik', style: TextStyle(fontSize: 11, color: AppColors.textGrey)),
            ),
            Divider(height: 1, color: Color(0xFFF1F5F9)),
            ListTile(
              leading: Icon(Icons.location_on_outlined, color: AppColors.badgeGreen),
              title: Text('Geofence Ruangan', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: Text('Titik dan radius ruangan diatur oleh admin', style: TextStyle(fontSize: 11, color: AppColors.textGrey)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      SizedBox(
        width: double.infinity,
        height: 46,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppColors.badgeRed),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () async {
            final hasActive = _overview?.activeSessions.isNotEmpty ?? false;
            final confirmed = await showLogoutConfirmDialog(
              context,
              title: 'Keluar dari Akun Dosen?',
              message: hasActive
                  ? 'Masih ada sesi presensi yang aktif. Sesi akan tetap berjalan di server meski Anda keluar. Yakin ingin logout?'
                  : 'Anda perlu login kembali untuk mengelola perkuliahan dan sesi presensi.',
            );
            if (!confirmed || !mounted) return;
            final navigator = Navigator.of(context);
            await SessionService.clearSession();
            navigator.pushReplacement(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            );
          },
          icon: const Icon(Icons.logout_rounded, color: AppColors.badgeRed, size: 18),
          label: const Text('Keluar dari Akun Dosen (Logout)', style: TextStyle(color: AppColors.badgeRed, fontWeight: FontWeight.bold)),
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }

  // ==========================================
  // HELPER WIDGETS
  // ==========================================
  Widget _buildAppHeader() {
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
            // Lonceng kanan atas: buka pengajuan dispensasi mahasiswa
            InkWell(
              onTap: () {
                final o = _overview;
                if (o == null) {
                  _showMessage('Data perkuliahan sedang dimuat.');
                  return;
                }
                _openDispensationReview(o);
              },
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
                  if ((_overview?.pendingDispensations.isNotEmpty ?? false))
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
                backgroundColor: Color(0xFFEDE9FE),
                child: Icon(Icons.person, color: AppColors.primary, size: 20),
              ),
            ),
          ],
        ),
      ],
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


  Widget _buildMetricTile({required String count, required String label, required String sublabel, required Color accentColor, required Color bgColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(count, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accentColor)),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: accentColor)),
            ],
          ),
          const SizedBox(height: 2),
          Text(sublabel, style: const TextStyle(fontSize: 9, color: AppColors.textGrey)),
        ],
      ),
    );
  }

  Widget _buildScheduleTile({
    required String title,
    required String subtitle,
    required String badgeText,
    required String badgeSubtext,
    required Color badgeColor,
    required Color badgeBg,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(badgeText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor)),
                Text(badgeSubtext, style: TextStyle(fontSize: 9, color: badgeColor.withValues(alpha: 0.8))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLecturerClassCard({
    required String title,
    required String subtitle,
    required String time,
    required String room,
    required String badgeText,
    required Color badgeColor,
    required bool canOpenSession,
    required VoidCallback onOpen,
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
              Expanded(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                child: Text(badgeText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
          const SizedBox(height: 4),
          Text('$time • $room', style: const TextStyle(fontSize: 12, color: AppColors.textGrey)),
          if (canOpenSession) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 38,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, elevation: 0),
                onPressed: onOpen,
                icon: const Icon(Icons.qr_code_2_rounded, size: 16, color: Colors.white),
                label: const Text('Buka Monitor & QR Code', style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistorySessionCard(String title, String detail, String recap, String pct) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
                const SizedBox(height: 4),
                Text(
                  recap,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            pct,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.badgeGreen,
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
}

/// Bottom sheet 1 pintu untuk membuka sesi Reguler, Workshop, atau Kuliah Tamu.
class _OpenSessionSheet extends StatefulWidget {
  final LecturerOverview overview;
  final String initialCategory;
  final ({bool canOpen, String reason}) Function(
    CourseEntity course,
    String category,
    bool requireGeofence,
  ) statusResolver;

  const _OpenSessionSheet({
    required this.overview,
    required this.initialCategory,
    required this.statusResolver,
  });

  @override
  State<_OpenSessionSheet> createState() => _OpenSessionSheetState();
}

class _OpenSessionSheetState extends State<_OpenSessionSheet> {
  late String _category = widget.initialCategory;
  bool _requireGeofence = true; // default Dual-Guard; khusus Event bisa diubah ke Bebas Jarak
  final TextEditingController _titleCtrl = TextEditingController();
  String? _titleError;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  bool get _isEvent => _category != 'Reguler';

  void _selectCategory(String value) {
    setState(() {
      _category = value;
      if (value == 'Reguler') {
        _requireGeofence = true;
      }
      _titleError = null;
    });
  }

  void _onPickCourse(CourseEntity course) {
    if (_isEvent) {
      final title = _titleCtrl.text.trim();
      if (title.length < 3) {
        setState(() => _titleError = 'Isi judul event minimal 3 karakter dulu.');
        return;
      }
      Navigator.pop(
        context,
        (course: course, category: _category, eventTitle: title, requireGeofence: _requireGeofence),
      );
      return;
    }
    Navigator.pop(
      context,
      (course: course, category: _category, eventTitle: null, requireGeofence: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.88;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 12 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Buka Sesi / Event',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _isEvent ? const Color(0xFFFFF7ED) : const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _isEvent ? 'Event Matkul' : 'Sesuai Jadwal',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _isEvent ? AppColors.badgeOrange : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Langkah 1: Pilih Kategori Sesi
              const Text(
                '1. Pilih Kategori Sesi',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textGrey),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _categoryChip(
                      value: 'Reguler',
                      label: 'Reguler',
                      icon: Icons.menu_book_rounded,
                      activeColor: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _categoryChip(
                      value: 'Workshop',
                      label: 'Workshop',
                      icon: Icons.build_circle_outlined,
                      activeColor: AppColors.badgeOrange,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _categoryChip(
                      value: 'Tamu',
                      label: 'Kuliah Tamu',
                      icon: Icons.groups_outlined,
                      activeColor: AppColors.badgeOrange,
                    ),
                  ),
                ],
              ),

              // Langkah 2 & 3 khusus Event (Judul Event + Mode Lokasi)
              if (_isEvent) ...[
                const SizedBox(height: 14),
                const Text(
                  '2. Judul Event (wajib)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textGrey),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) {
                    if (_titleError != null) setState(() => _titleError = null);
                  },
                  decoration: InputDecoration(
                    hintText: _category == 'Tamu'
                        ? 'Contoh: Guest Lecture Mobile Architecture'
                        : 'Contoh: Workshop Flutter Dasar',
                    errorText: _titleError,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFFFFBF5),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFFED7AA)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFFED7AA)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.badgeOrange, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '3. Mode Lokasi Presensi',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textGrey),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _locationModeChip(
                        requireGeo: true,
                        title: 'Lokasi Ruangan',
                        subtitle: 'Dual-Guard (QR + GPS)',
                        icon: Icons.location_on_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _locationModeChip(
                        requireGeo: false,
                        title: 'Bebas Jarak',
                        subtitle: 'Luar Kampus / Online',
                        icon: Icons.public_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _requireGeofence
                      ? 'Acara di kampus: dosen & mahasiswa wajib berada di dalam radius ruangan.'
                      : 'Acara luar kampus / online: tanpa cek jarak GPS, tetap pakai QR dinamis 30 detik.',
                  style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
                ),
              ],

              const SizedBox(height: 14),
              Text(
                _isEvent ? '4. Pilih Mata Kuliah Induk' : '2. Pilih Mata Kuliah',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textGrey),
              ),
              const SizedBox(height: 6),

              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.overview.courses.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  itemBuilder: (_, idx) {
                    final c = widget.overview.courses[idx];
                    final effectiveGeo = _isEvent ? _requireGeofence : true;
                    final st = widget.statusResolver(c, _category, effectiveGeo);
                    final accent = _isEvent ? AppColors.badgeOrange : AppColors.primary;
                    final roomInfo = (_isEvent && !_requireGeofence)
                        ? 'Bebas Lokasi'
                        : (c.room?.name ?? 'Tanpa ruangan');
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      enabled: st.canOpen,
                      title: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: st.canOpen ? AppColors.textDark : AppColors.textGrey,
                        ),
                      ),
                      subtitle: Text(
                        '${c.code} • $roomInfo\n${st.reason}',
                        style: TextStyle(
                          fontSize: 11,
                          color: st.canOpen ? AppColors.textGrey : AppColors.badgeOrange,
                        ),
                      ),
                      isThreeLine: true,
                      trailing: Icon(
                        st.canOpen ? Icons.arrow_forward_ios_rounded : Icons.lock_clock_rounded,
                        size: st.canOpen ? 16 : 20,
                        color: st.canOpen ? accent : AppColors.badgeOrange,
                      ),
                      onTap: st.canOpen ? () => _onPickCourse(c) : null,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _locationModeChip({
    required bool requireGeo,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _requireGeofence == requireGeo;
    final activeColor = requireGeo ? AppColors.primary : AppColors.badgeOrange;
    return InkWell(
      onTap: () => setState(() => _requireGeofence = requireGeo),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.1) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeColor : const Color(0xFFE2E8F0),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: isSelected ? activeColor : AppColors.textGrey),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? activeColor : AppColors.textDark,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.textGrey),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryChip({
    required String value,
    required String label,
    required IconData icon,
    required Color activeColor,
  }) {
    final isSelected = _category == value;
    return InkWell(
      onTap: () => _selectCategory(value),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeColor : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: isSelected ? Colors.white : AppColors.textGrey),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : AppColors.textDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}