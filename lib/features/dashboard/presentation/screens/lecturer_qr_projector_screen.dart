import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/constants/session_types.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/services/attendance_service.dart';
import '../../../../core/services/qr_token_service.dart';
import '../../../../core/services/class_session_service.dart';
import '../../../../core/services/session_service.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../../session_roster/data/repositories/session_roster_repository_impl.dart';
import '../../../session_roster/domain/entities/session_roster.dart';
import '../../../session_roster/domain/usecases/get_session_roster.dart';

/// Mode orientasi layar proyektor.
/// auto = bawaan (otomatis mengikuti posisi & pengaturan rotasi HP tanpa perlu tekan tombol),
/// landscape = kunci mendatar (untuk mirror ke proyektor/TV), portrait = kunci tegak.
enum _OrientationMode { auto, landscape, portrait }

class LecturerQrProjectorScreen extends StatefulWidget {
  final String sessionId;
  final String courseName;
  final String roomName;
  final String sessionType; // reguler | workshop | kuliah_tamu
  final String? parentCourseName; // nama mata kuliah induk bila ini adalah event
  final bool requireGeofence;
  final String? lecturerId;

  const LecturerQrProjectorScreen({
    super.key,
    required this.sessionId,
    this.courseName = 'Pemrograman Mobile',
    this.roomName = 'Lab Komputer 301',
    this.sessionType = 'reguler',
    this.parentCourseName,
    this.requireGeofence = true,
    this.lecturerId,
  });

  @override
  State<LecturerQrProjectorScreen> createState() => _LecturerQrProjectorScreenState();
}

class _LecturerQrProjectorScreenState extends State<LecturerQrProjectorScreen> {
  final _supabase = Supabase.instance.client;

  String _currentQrPayload = '';
  String? _qrSecret; // rahasia HMAC per sesi (FR-15); null = token lama
  int _secondsLeft = QrTokenService.tokenTtlSeconds;
  int _currentBlock = 0;
  _OrientationMode _orientationMode = _OrientationMode.auto;
  Timer? _qrRefreshTimer;
  RealtimeChannel? _attendanceChannel;

  List<Map<String, dynamic>> _attendees = [];
  bool _isLoadingInitialData = true;

  // Daftar peserta (KRS) untuk tab "Belum Hadir"
  final GetSessionRoster _getRoster = GetSessionRoster(SessionRosterRepositoryImpl());
  List<RosterEntry> _roster = [];
  bool _isLoadingRoster = true;
  bool _showAbsent = false;

  @override
  void initState() {
    super.initState();
    _enterProjectorMode();
    _fetchExistingAttendance();
    _loadRoster();
    _initQr();
    _subscribeToLiveAttendance();
  }

  // FR-04: sembunyikan status bar (immersive sticky), layar tetap menyala,
  // dan orientasi default mengikuti posisi/pengaturan HP (bisa dikunci manual lewat tombol).
  void _enterProjectorMode() {
    _applyOrientation();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();
  }

  void _applyOrientation() {
    switch (_orientationMode) {
      case _OrientationMode.landscape:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
      case _OrientationMode.portrait:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
        break;
      case _OrientationMode.auto:
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
        break;
    }
  }

  String get _orientationLabel {
    switch (_orientationMode) {
      case _OrientationMode.auto:
        return 'Otomatis (ikuti HP)';
      case _OrientationMode.landscape:
        return 'Kunci Landscape (proyektor)';
      case _OrientationMode.portrait:
        return 'Kunci Potret';
    }
  }

  IconData get _orientationIcon {
    switch (_orientationMode) {
      case _OrientationMode.landscape:
        return Icons.screen_lock_landscape_rounded;
      case _OrientationMode.portrait:
        return Icons.screen_lock_portrait_rounded;
      case _OrientationMode.auto:
        return Icons.screen_rotation_rounded;
    }
  }

  // Ganti mode: landscape -> potret -> otomatis -> landscape
  void _cycleOrientation() {
    setState(() {
      _orientationMode =
          _OrientationMode.values[(_orientationMode.index + 1) % _OrientationMode.values.length];
    });
    _applyOrientation();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text('Orientasi: $_orientationLabel'),
        ),
      );
  }

  void _exitProjectorMode() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.disable();
  }

  Future<void> _confirmEndSession() async {
    final absent = _pendingEntries.where((e) => e.isAbsent).length;
    final requireJournal = _attendees.isNotEmpty;

    final result = await showDialog<({String action, String? topic})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EndSessionDialog(
        absentCount: absent,
        requireJournal: requireJournal,
      ),
    );
    if (result == null || !mounted) return;
    if (result.action == 'hide') {
      Navigator.pop(context);
      return;
    }
    if (result.action != 'end') return;

    try {
      await ClassSessionService.endSession(widget.sessionId, topic: result.topic);
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text(
            ErrorMessageHelper.friendly(
              e,
              networkMessage: 'Tidak ada koneksi internet. Gagal mengakhiri sesi.',
              fallback: 'Gagal mengakhiri sesi. Silakan coba lagi.',
            ),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _exitProjectorMode();
    _qrRefreshTimer?.cancel();
    if (_attendanceChannel != null) {
      _supabase.removeChannel(_attendanceChannel!);
    }
    super.dispose();
  }

  // Peserta terdaftar (KRS) beserta statusnya saat proyektor dibuka
  Future<void> _loadRoster() async {
    try {
      final roster = await _getRoster(widget.sessionId);
      if (!mounted) return;
      setState(() {
        _roster = roster.entries;
        _isLoadingRoster = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingRoster = false);
    }
  }

  Set<String> get _attendeeIds {
    final ids = <String>{};
    for (final a in _attendees) {
      final p = a['profiles'];
      if (p is Map<String, dynamic> && p['id'] != null) ids.add(p['id'].toString());
    }
    return ids;
  }

  /// Peserta yang belum presensi (termasuk yang izin/sakit disetujui),
  /// otomatis berkurang saat mahasiswa memindai QR secara realtime.
  List<RosterEntry> get _pendingEntries {
    final present = _attendeeIds;
    return _roster.where((e) => !e.isPresent && !present.contains(e.studentId)).toList();
  }

  // 1. Ambil data mahasiswa yang sudah hadir sebelum proyektor dibuka
  Future<void> _fetchExistingAttendance() async {
    try {
      dynamic data;
      try {
        data = await _supabase
            .from('attendance_logs')
            .select(
              'id, verified_distance, scanned_at, verification_method, manual_reason, '
              'profiles(id, name, identifier_id)',
            )
            .eq('session_id', widget.sessionId)
            .order('scanned_at', ascending: false);
      } on PostgrestException catch (e) {
        final msg = e.message.toLowerCase();
        if (e.code == '42703' ||
            msg.contains('verification_method') ||
            msg.contains('manual_reason')) {
          data = await _supabase
              .from('attendance_logs')
              .select('id, verified_distance, scanned_at, profiles(id, name, identifier_id)')
              .eq('session_id', widget.sessionId)
              .order('scanned_at', ascending: false);
        } else {
          rethrow;
        }
      }

      if (mounted) {
        setState(() {
          _attendees = List<Map<String, dynamic>>.from(data as List);
          _isLoadingInitialData = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingInitialData = false);
    }
  }

  // 2. Putar token QR dinamis setiap 30 detik (selaras dengan blok waktu token)
  Future<void> _initQr() async {
    _qrSecret = await ClassSessionService.getQrSecret(widget.sessionId);
    if (!mounted) return;
    _startDynamicQrCycle();
  }

  void _startDynamicQrCycle() {
    _currentBlock = QrTokenService.currentBlock();
    _secondsLeft = QrTokenService.secondsRemaining();
    _generateNewQrToken();

    _qrRefreshTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      final block = QrTokenService.currentBlock();
      setState(() {
        _secondsLeft = QrTokenService.secondsRemaining();
        if (block != _currentBlock) {
          _currentBlock = block;
          _generateNewQrToken();
        }
      });
    });
  }

  void _generateNewQrToken() {
    // Panggil method generateSessionPayload langsung dari QrTokenService
    final payload = QrTokenService.generateSessionPayload(
      widget.sessionId,
      sessionSecret: _qrSecret,
    );
    setState(() {
      _currentQrPayload = payload;
    });
  }

  // 3. Dengarkan event INSERT baru secara realtime dari Supabase
  void _subscribeToLiveAttendance() {
    _attendanceChannel = _supabase
        .channel('public:attendance_logs:session_${widget.sessionId}')
        .onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'attendance_logs',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'session_id',
        value: widget.sessionId,
      ),
      callback: (payload) async {
        final newRecord = payload.newRecord;
        final studentId = newRecord['student_id'];

        // Tarik identitas profil mahasiswa yang baru masuk
        final studentProfile = await _supabase
            .from('profiles')
            .select('id, name, identifier_id')
            .eq('id', studentId)
            .maybeSingle();

        if (!mounted) return;
        setState(() {
          final newId = newRecord['id'];
          final alreadyListed =
              newId != null && _attendees.any((a) => a['id'] == newId);
          if (!alreadyListed) {
            _attendees.insert(0, {
              'id': newRecord['id'],
              'verified_distance': newRecord['verified_distance'],
              'scanned_at': newRecord['scanned_at'],
              'verification_method': newRecord['verification_method'],
              'manual_reason': newRecord['manual_reason'],
              'profiles': studentProfile ?? {'name': 'Mahasiswa', 'identifier_id': '-'},
            });
          }
        });
      },
    )
        .subscribe();
  }

  @override
  Widget build(BuildContext context) {
    final isWideAppBar = MediaQuery.of(context).size.width >= 600;
    final normalizedType = SessionTypes.normalize(widget.sessionType);
    final isEvent = normalizedType != 'reguler';
    final badgeColor = isEvent ? AppColors.badgeOrange : AppColors.primary;
    final locationLabel = widget.requireGeofence ? widget.roomName : 'Bebas Jarak (QR Dinamis)';
    final subtitleText = isEvent && widget.parentCourseName != null
        ? '${widget.parentCourseName} • $locationLabel'
        : '$locationLabel • Sesi Aktif';

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A), // Latar gelap elegan untuk proyektor
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali (sesi tetap aktif)',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: badgeColor.withValues(alpha: 0.7)),
                  ),
                  child: Text(
                    SessionTypes.label(normalizedType).toUpperCase(),
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: badgeColor),
                  ),
                ),
                Expanded(
                  child: Text(
                    widget.courseName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ],
            ),
            Text(
              subtitleText,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Orientasi: $_orientationLabel (ketuk untuk kunci/ubah)',
            icon: Icon(_orientationIcon, color: const Color(0xFF94A3B8), size: 20),
            onPressed: _cycleOrientation,
          ),
          TextButton.icon(
            onPressed: _confirmEndSession,
            icon: const Icon(Icons.stop_circle_outlined, color: Color(0xFFF87171), size: 18),
            label: Text(
              isWideAppBar ? 'Akhiri Sesi' : 'Akhiri',
              style: const TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
          if (isWideAppBar)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.badgeGreen.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.badgeGreen),
              ),
              child: const Row(
                children: [
                  Icon(Icons.sensors_rounded, color: AppColors.badgeGreen, size: 16),
                  SizedBox(width: 6),
                  Text(
                    'REALTIME RADAR',
                    style: TextStyle(color: AppColors.badgeGreen, fontWeight: FontWeight.bold, fontSize: 11),
                  ),
                ],
              ),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 700;

          final panels = <Widget>[
            Expanded(
              flex: 5,
              child: _buildQrPanel(isWide: isWide, maxWidth: constraints.maxWidth),
            ),
            isWide
                ? Container(width: 1, color: const Color(0xFF1E293B))
                : Container(height: 1, color: const Color(0xFF1E293B)),
            Expanded(flex: 4, child: _buildAttendeePanel()),
          ];

          // Landscape/tablet: kiri-kanan. Portrait: atas-bawah.
          return isWide
              ? Row(children: panels)
              : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: panels,
          );
        },
      ),
    );
  }

  // ================
  // PANEL QR DINAMIS
  // ================
  Widget _buildQrPanel({required bool isWide, required double maxWidth}) {
    // Landscape: tetap 260. Portrait: menyesuaikan lebar layar (160-220).
    final qrSize = isWide ? 260.0 : (maxWidth - 92).clamp(160.0, 220.0).toDouble();

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.25),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: _currentQrPayload.isEmpty
                  ? SizedBox(
                width: qrSize,
                height: qrSize,
                child: const Center(child: CircularProgressIndicator()),
              )
                  : QrImageView(
                data: _currentQrPayload,
                version: QrVersions.auto,
                size: qrSize,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Color(0xFF0F172A),
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Indikator Siklus Refresh Token
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    value: _secondsLeft / QrTokenService.tokenTtlSeconds,
                    strokeWidth: 2.5,
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                    backgroundColor: const Color(0xFF334155),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Token berganti dalam $_secondsLeft detik',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
            widget.requireGeofence
                ? 'Pastikan mahasiswa berada di dalam radius presensi ruangan'
                : 'Event Bebas Jarak: mahasiswa cukup memindai QR dinamis ini',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
          ),
            const SizedBox(height: 4),
            const Text(
              'Keluar lewat tombol Kembali tidak menutup sesi — bisa dilanjutkan lagi kapan saja',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF475569), fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // PANEL DAFTAR KEHADIRAN REALTIME
  // ==========================================
  Widget _tabChip(String label, {required bool selected, required Color color, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? color : const Color(0xFF334155)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF94A3B8),
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildAttendeePanel() {
    final pending = _pendingEntries;
    final absentCount = pending.where((e) => e.isAbsent).length;

    return Container(
      color: const Color(0xFF131D31),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _tabChip(
                'Hadir (${_attendees.length})',
                selected: !_showAbsent,
                color: AppColors.primary,
                onTap: () => setState(() => _showAbsent = false),
              ),
              _tabChip(
                'Belum Hadir ($absentCount)',
                selected: _showAbsent,
                color: AppColors.badgeRed,
                onTap: () => setState(() => _showAbsent = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(child: _showAbsent ? _buildAbsentList(pending) : _buildHadirList()),
        ],
      ),
    );
  }

  Widget _buildHadirList() {
    if (_isLoadingInitialData) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_attendees.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.qr_code_scanner_rounded, size: 48, color: Color(0xFF475569)),
            SizedBox(height: 10),
            Text(
              'Menunggu mahasiswa memindai QR...',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: _attendees.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = _attendees[index];
        final profile = item['profiles'] as Map<String, dynamic>?;
        final name = profile?['name'] ?? 'Mahasiswa';
        final nim = profile?['identifier_id'] ?? '-';
        final isManual = item['verification_method']?.toString() == 'manual';
        final manualReason = (item['manual_reason'] ?? '').toString().trim();
        final dist = item['verified_distance'] != null
            ? '${(item['verified_distance'] as num).toStringAsFixed(1)}m'
            : 'Terverifikasi';
        final badgeColor = isManual ? AppColors.badgeOrange : AppColors.badgeGreen;
        final badgeText = isManual ? 'Manual' : dist;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: badgeColor.withValues(alpha: 0.15),
                child: Icon(
                  isManual ? Icons.how_to_reg_rounded : Icons.check_rounded,
                  color: badgeColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      'NIM: $nim',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                    ),
                    if (isManual && manualReason.isNotEmpty)
                      Text(
                        'Alasan: $manualReason',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.badgeOrange, fontSize: 10.5),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAbsentList(List<RosterEntry> pending) {
    if (_isLoadingRoster) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_roster.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Belum ada peserta terdaftar (KRS) untuk mata kuliah ini.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
        ),
      );
    }
    if (pending.isEmpty) {
      return const Center(
        child: Text(
          'Semua peserta sudah hadir.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
        ),
      );
    }

    return ListView.separated(
      itemCount: pending.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final e = pending[index];
        final excused = e.isExcused;
        final color = excused ? AppColors.badgeOrange : AppColors.badgeRed;
        final label = e.status == 'sakit' ? 'Sakit' : (e.status == 'izin' ? 'Izin' : 'Belum hadir');

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(
                  excused ? Icons.assignment_turned_in_outlined : Icons.person_off_rounded,
                  color: color,
                  size: 17,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      'NIM: ${e.nim}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  label,
                  style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _promptManualAttendance(e),
                icon: const Icon(Icons.how_to_reg_rounded, size: 14, color: Colors.white),
                label: const Text(
                  'Hadir',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _promptManualAttendance(RosterEntry entry) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ManualAttendanceDialog(entry: entry),
    );
    if (reason == null || !mounted) return;

    final lecturerId = widget.lecturerId ?? (await SessionService.getSession())['userId'];
    if (lecturerId == null || lecturerId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text('Identitas dosen tidak valid. Silakan login ulang.'),
        ),
      );
      return;
    }

    final result = await AttendanceService.submitManualAttendance(
      sessionId: widget.sessionId,
      studentId: entry.studentId,
      lecturerId: lecturerId,
      reason: reason,
    );
    if (!mounted) return;

    if (result['success'] == true) {
      await Future.wait([_fetchExistingAttendance(), _loadRoster()]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeGreen,
          content: Text('${entry.name} dicatat hadir (Manual) & masuk Log Audit.'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.badgeRed,
          content: Text(result['message']?.toString() ?? 'Gagal mencatat presensi manual.'),
        ),
      );
    }
  }
}

/// Dialog konfirmasi akhir sesi dengan jurnal/materi pertemuan wajib bila sudah ada yang hadir.
class _EndSessionDialog extends StatefulWidget {
  final int absentCount;
  final bool requireJournal;

  const _EndSessionDialog({
    required this.absentCount,
    required this.requireJournal,
  });

  @override
  State<_EndSessionDialog> createState() => _EndSessionDialogState();
}

class _EndSessionDialogState extends State<_EndSessionDialog> {
  final TextEditingController _topicCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _topicCtrl.dispose();
    super.dispose();
  }

  void _submitEnd() {
    final topic = _topicCtrl.text.trim();
    if (widget.requireJournal && topic.length < 3) {
      setState(() {
        _error = 'Isi jurnal/materi pertemuan (minimal 3 karakter) sebagai bukti perkuliahan.';
      });
      return;
    }
    Navigator.pop(context, (action: 'end', topic: topic.isEmpty ? null : topic));
  }

  @override
  Widget build(BuildContext context) {
    final statusNote = !widget.requireJournal
        ? 'Belum ada mahasiswa yang hadir. Sesi ditutup tanpa dihitung sebagai pertemuan.'
        : (widget.absentCount > 0
            ? 'Setelah diakhiri, presensi ditutup dan ${widget.absentCount} mahasiswa yang belum hadir akan dihitung alpa.'
            : 'Setelah diakhiri, mahasiswa tidak bisa lagi melakukan presensi pada sesi ini.');

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Akhiri Sesi Presensi',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(statusNote, style: const TextStyle(fontSize: 12, color: AppColors.textDark, height: 1.4)),
            const SizedBox(height: 8),
            const Text(
              'Tips: jika HP hanya ingin dipakai sebentar, pilih "Tutup Layar Saja" agar sesi tetap aktif dan bisa dilanjutkan.',
              style: TextStyle(fontSize: 11, color: AppColors.textGrey, height: 1.35),
            ),
            if (widget.requireJournal) ...[
              const SizedBox(height: 14),
              const Text(
                'Jurnal / Materi Pertemuan (Wajib)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _topicCtrl,
                maxLength: 200,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  hintText: 'Contoh: Pertemuan 5 - State Management & Navigasi',
                  hintStyle: const TextStyle(fontSize: 12),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(_error!, style: const TextStyle(fontSize: 11, color: AppColors.badgeRed)),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, (action: 'cancel', topic: null)),
          child: const Text('Batal', style: TextStyle(color: AppColors.textGrey)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, (action: 'hide', topic: null)),
          child: const Text('Tutup Layar Saja'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.badgeRed,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: _submitEnd,
          child: const Text('Akhiri Sesi', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

/// Dialog alasan wajib untuk Presensi Manual Ter-audit oleh dosen di kelas.
class _ManualAttendanceDialog extends StatefulWidget {
  final RosterEntry entry;

  const _ManualAttendanceDialog({required this.entry});

  @override
  State<_ManualAttendanceDialog> createState() => _ManualAttendanceDialogState();
}

class _ManualAttendanceDialogState extends State<_ManualAttendanceDialog> {
  static const List<String> _presets = [
    'HP mati / habis baterai',
    'Lupa bawa HP',
    'Kamera / GPS bermasalah',
  ];

  final TextEditingController _reasonCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final err = AttendanceService.validateManualReason(_reasonCtrl.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, _reasonCtrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Row(
        children: [
          Icon(Icons.how_to_reg_rounded, color: AppColors.primary, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Catat Hadir Manual',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.entry.name} (${widget.entry.nim})',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Presensi manual akan ditandai sebagai Manual dan dicatat di Log Audit Admin.',
              style: TextStyle(fontSize: 11.5, color: AppColors.badgeOrange, height: 1.35),
            ),
            const SizedBox(height: 12),
            const Text(
              'Pilih cepat alasan (atau ketik di bawah):',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textGrey),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in _presets)
                  ActionChip(
                    label: Text(p, style: const TextStyle(fontSize: 11)),
                    onPressed: () {
                      setState(() {
                        _reasonCtrl.text = p;
                        _error = null;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              maxLength: 150,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: 'Alasan presensi manual (Wajib)',
                hintText: 'Contoh: Hadir di kelas, HP mati total',
                hintStyle: const TextStyle(fontSize: 12),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(_error!, style: const TextStyle(fontSize: 11, color: AppColors.badgeRed)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal', style: TextStyle(color: AppColors.textGrey)),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
          label: const Text(
            'Catat Hadir',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
