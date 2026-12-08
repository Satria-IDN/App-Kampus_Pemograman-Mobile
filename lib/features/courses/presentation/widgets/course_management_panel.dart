import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../rooms/data/repositories/room_repository_impl.dart';
import '../../../rooms/domain/entities/room_entity.dart';
import '../../../rooms/domain/usecases/room_usecases.dart';
import '../../data/repositories/course_repository_impl.dart';
import '../../domain/entities/course_admin_entities.dart';
import '../../domain/services/krs_helper.dart';
import '../../domain/usecases/course_usecases.dart';

const List<String> _dayNames = [
  'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
];

/// Pemilih jam 24 jam berbasis roda gulir (scroll wheel) tanpa jam analog,
/// dilengkapi tombol opsional untuk ketik angka langsung.
Future<TimeOfDay?> _pickTime24(BuildContext context, TimeOfDay initial) {
  return showDialog<TimeOfDay>(
    context: context,
    builder: (_) => _TimeWheelDialog(initial: initial),
  );
}

class _TimeWheelDialog extends StatefulWidget {
  final TimeOfDay initial;
  const _TimeWheelDialog({required this.initial});

  @override
  State<_TimeWheelDialog> createState() => _TimeWheelDialogState();
}

class _TimeWheelDialogState extends State<_TimeWheelDialog> {
  late int _hour = widget.initial.hour;
  late int _minute = widget.initial.minute;
  late final FixedExtentScrollController _hourCtrl =
      FixedExtentScrollController(initialItem: widget.initial.hour);
  late final FixedExtentScrollController _minuteCtrl =
      FixedExtentScrollController(initialItem: widget.initial.minute);

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  Future<void> _switchToKeyboardInput() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
      initialEntryMode: TimePickerEntryMode.inputOnly,
      helpText: 'Masukkan jam (24 jam)',
      hourLabelText: 'Jam',
      minuteLabelText: 'Menit',
      cancelText: 'Batal',
      confirmText: 'Pilih',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      Navigator.pop(context, picked);
    }
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      title: const Text(
        'Pilih Jam (24 Jam)',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark),
      ),
      content: SizedBox(
        width: 260,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: const Color(0xFFEDE9FE),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _switchToKeyboardInput,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    '${_two(_hour)} : ${_two(_minute)}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Ketuk angka jam untuk ketik manual',
              style: TextStyle(fontSize: 10, color: AppColors.textGrey),
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Expanded(
                  child: Center(
                    child: Text('Jam', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textGrey)),
                  ),
                ),
                SizedBox(width: 16),
                Expanded(
                  child: Center(
                    child: Text('Menit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textGrey)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 160,
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoPicker(
                      scrollController: _hourCtrl,
                      itemExtent: 38,
                      looping: true,
                      onSelectedItemChanged: (v) => setState(() => _hour = v),
                      children: List.generate(
                        24,
                        (i) => Center(
                          child: Text(
                            _two(i),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textDark),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Text(
                    ':',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textDark),
                  ),
                  Expanded(
                    child: CupertinoPicker(
                      scrollController: _minuteCtrl,
                      itemExtent: 38,
                      looping: true,
                      onSelectedItemChanged: (v) => setState(() => _minute = v),
                      children: List.generate(
                        60,
                        (i) => Center(
                          child: Text(
                            _two(i),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textDark),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal', style: TextStyle(color: AppColors.textGrey)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: () => Navigator.pop(context, TimeOfDay(hour: _hour, minute: _minute)),
          child: const Text('Pilih', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

/// Dropdown ruangan yang dipakai di form matkul dan form jadwal.
class _RoomDropdown extends StatelessWidget {
  final List<RoomEntity> rooms;
  final String? value;
  final ValueChanged<String?> onChanged;
  final InputDecoration decoration;

  const _RoomDropdown({
    required this.rooms,
    required this.value,
    required this.onChanged,
    required this.decoration,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null && rooms.any((r) => r.id == value);
    return DropdownButtonFormField<String>(
      initialValue: hasValue ? value : null,
      isExpanded: true,
      decoration: decoration,
      hint: const Text('Belum diatur', style: TextStyle(fontSize: 13)),
      items: rooms
          .where((r) => r.id != null)
          .map((r) => DropdownMenuItem<String>(
                value: r.id,
                child: Text(
                  '${r.name}${r.isActive ? '' : ' (nonaktif)'} • radius ${r.radiusMeter} m',
                  overflow: TextOverflow.ellipsis,
                ),
              ))
          .toList(),
      onChanged: onChanged,
    );
  }
}

/// Panel admin: daftar mata kuliah dari database, tambah matkul beserta
/// jadwal mingguan, dan hapus matkul.
class CourseManagementPanel extends StatefulWidget {
  const CourseManagementPanel({super.key});

  @override
  State<CourseManagementPanel> createState() => CourseManagementPanelState();
}

class CourseManagementPanelState extends State<CourseManagementPanel> {
  final CourseRepositoryImpl _repo = CourseRepositoryImpl();

  late final GetAdminCourses _getCourses = GetAdminCourses(_repo);
  late final GetLecturers _getLecturers = GetLecturers(_repo);
  late final CreateCourse _createCourse = CreateCourse(_repo);
  late final DeleteCourse _deleteCourse = DeleteCourse(_repo);
  late final SetCourseSchedules _setSchedules = SetCourseSchedules(_repo);
  late final GetStudents _getStudents = GetStudents(_repo);
  late final GetEnrolledStudentIds _getEnrolled = GetEnrolledStudentIds(_repo);
  late final SaveEnrollments _saveEnrollments = SaveEnrollments(_repo);
  late final SetStudentsKrsLock _setKrsLock = SetStudentsKrsLock(_repo);
  late final AssignRoomToCourse _assignRoom = AssignRoomToCourse(_repo);
  late final GetRooms _getRooms = GetRooms(RoomRepositoryImpl());

  /// Daftar ruangan untuk dropdown. Bila gagal dimuat, form tetap bisa dipakai tanpa ruangan.
  Future<List<RoomEntity>> _loadRooms() async {
    try {
      return await _getRooms();
    } catch (_) {
      return const [];
    }
  }

  List<AdminCourseEntity> _courses = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data = await _getCourses();
      if (!mounted) return;
      setState(() {
        _courses = data;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _isLoading = false;
      });
    }
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: error ? AppColors.badgeRed : AppColors.badgeGreen,
        content: Text(message),
      ),
    );
  }

  /// Dipanggil dari luar (tombol + di header tab) untuk membuka form matkul.
  Future<void> openEditor() async {
    List<LecturerOption> lecturers;
    try {
      lecturers = await _getLecturers();
    } catch (e) {
      if (!mounted) return;
      _toast('Gagal memuat daftar dosen: $e', error: true);
      return;
    }
    if (!mounted) return;

    if (lecturers.isEmpty) {
      _toast('Belum ada akun dosen. Tambahkan akun dosen di menu Kelola Akun.', error: true);
      return;
    }

    final rooms = await _loadRooms();
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CourseEditorSheet(
        lecturers: lecturers,
        rooms: rooms,
        onSave: _createCourse.call,
      ),
    );

    if (saved == true) {
      if (!mounted) return;
      _toast('Mata kuliah tersimpan.');
      await _load();
    }
  }

  // Atur jadwal mingguan: menentukan hari dan jam sesi boleh dibuka dosen,
  // sekaligus ruangan kuliahnya (satu kali isi).
  Future<void> _openScheduleEditor(AdminCourseEntity course) async {
    final rooms = await _loadRooms();
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ScheduleSheet(
        course: course,
        rooms: rooms,
        onSave: (slots, roomId) async {
          await _setSchedules(course.id, slots);
          if (roomId != course.roomId) {
            await _assignRoom(course.id, roomId);
          }
        },
      ),
    );

    if (saved == true) {
      if (!mounted) return;
      _toast('Jadwal ${course.code} diperbarui.');
      await _load();
    }
  }

  // Kelola peserta (KRS): pilih mahasiswa yang mengambil mata kuliah ini
  Future<void> _openEnrollment(AdminCourseEntity course) async {
    List<StudentOption> students;
    Set<String> enrolled;
    try {
      students = await _getStudents();
      enrolled = await _getEnrolled(course.id);
    } catch (e) {
      if (!mounted) return;
      _toast('Gagal memuat data peserta: $e', error: true);
      return;
    }
    if (!mounted) return;

    if (students.isEmpty) {
      _toast('Belum ada akun mahasiswa. Tambahkan di menu Kelola Akun.', error: true);
      return;
    }

    final otherCourses = _courses
        .where((c) => c.id != course.id && c.studentCount > 0)
        .toList();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _EnrollmentSheet(
        course: course,
        students: students,
        initial: enrolled,
        otherCourses: otherCourses,
        loadCourseEnrolledIds: _getEnrolled.call,
        onSave: (ids) => _saveEnrollments(course.id, ids),
      ),
    );

    if (saved == true) {
      if (!mounted) return;
      _toast('Peserta ${course.code} diperbarui.');
      await _load();
    }
  }

  /// Panel kontrol kunci KRS mahasiswa: Admin dapat membuka atau mengunci akses
  /// pengisian KRS mandiri per mahasiswa maupun secara massal.
  Future<void> _openKrsLockControl() async {
    List<StudentOption> students;
    try {
      students = await _getStudents();
    } catch (e) {
      if (!mounted) return;
      _toast('Gagal memuat daftar mahasiswa: $e', error: true);
      return;
    }
    if (!mounted) return;

    if (students.isEmpty) {
      _toast('Belum ada akun mahasiswa.', error: true);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _KrsLockSheet(
        initialStudents: students,
        onSetLock: _setKrsLock.call,
      ),
    );
  }

  Future<void> _confirmDelete(AdminCourseEntity course) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus mata kuliah?'),
        content: Text(
          '${course.code} - ${course.name} akan dihapus beserta jadwal, KRS, '
          'sesi, dan riwayat presensinya. Tindakan ini tidak bisa dibatalkan.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: AppColors.badgeRed)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _deleteCourse(course.id);
      if (!mounted) return;
      _toast('Mata kuliah ${course.code} dihapus.');
      await _load();
    } catch (e) {
      if (!mounted) return;
      _toast('$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> body = [];

    if (_isLoading) {
      body.add(const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      ));
    } else if (_error != null) {
      body.add(Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Text(
              'Gagal memuat mata kuliah.\n$_error',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.badgeRed),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _load, child: const Text('Coba lagi')),
          ],
        ),
      ));
    } else if (_courses.isEmpty) {
      body.add(Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: const Text(
          'Belum ada mata kuliah. Tekan tombol + untuk menambahkan.',
          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
        ),
      ));
    } else {
      for (final c in _courses) {
        body.add(_buildCourseTile(c));
        body.add(const SizedBox(height: 10));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Master Kurikulum & Matkul',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: const Color(0xFFEDE9FE),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _openKrsLockControl,
                  icon: const Icon(Icons.lock_open_rounded, size: 15),
                  label: const Text(
                    'Kunci KRS',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Muat ulang',
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.textGrey),
                  onPressed: _isLoading ? null : _load,
                ),
                IconButton(
                  tooltip: 'Tambah mata kuliah',
                  icon: const Icon(Icons.add_circle_outline_rounded, color: AppColors.primary),
                  onPressed: openEditor,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          _isLoading ? 'Memuat data...' : 'Total ${_courses.length} mata kuliah terdaftar',
          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
        ),
        const SizedBox(height: 14),
        ...body,
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _buildCourseTile(AdminCourseEntity c) {
    final scheduleText = c.schedules.isEmpty
        ? 'Jadwal belum diatur'
        : c.schedules
            .map((s) => '${_dayNames[s.dayOfWeek - 1]} ${s.startTime}-${s.endTime}')
            .join(' • ');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary)),
                const SizedBox(height: 2),
                Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                const SizedBox(height: 2),
                Text(
                  '${c.sks} SKS • ${c.lecturerName ?? 'Dosen belum diatur'} • ${c.studentCount} mahasiswa',
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
                const SizedBox(height: 2),
                Text(scheduleText, style: const TextStyle(fontSize: 10, color: AppColors.textGrey)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    c.roomName ?? 'Ruangan belum diatur',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: c.roomName == null ? AppColors.badgeOrange : AppColors.textDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Column(
            children: [
              IconButton(
                tooltip: 'Atur jadwal',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.schedule_rounded, color: AppColors.primary, size: 21),
                onPressed: () => _openScheduleEditor(c),
              ),
              IconButton(
                tooltip: 'Kelola peserta (KRS)',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.groups_rounded, color: AppColors.primary, size: 22),
                onPressed: () => _openEnrollment(c),
              ),
              IconButton(
                tooltip: 'Hapus',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.badgeRed, size: 20),
                onPressed: () => _confirmDelete(c),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ==========================================
// FORM TAMBAH MATA KULIAH (BOTTOM SHEET)
// ==========================================
class _ScheduleDraft {
  int dayOfWeek;
  TimeOfDay start;
  TimeOfDay end;

  _ScheduleDraft({required this.dayOfWeek, required this.start, required this.end});

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  CourseScheduleEntity toEntity() => CourseScheduleEntity(
        dayOfWeek: dayOfWeek,
        startTime: _fmt(start),
        endTime: _fmt(end),
      );
}

class _CourseEditorSheet extends StatefulWidget {
  final List<LecturerOption> lecturers;
  final List<RoomEntity> rooms;
  final Future<void> Function(NewCourseInput input) onSave;

  const _CourseEditorSheet({required this.lecturers, required this.rooms, required this.onSave});

  @override
  State<_CourseEditorSheet> createState() => _CourseEditorSheetState();
}

class _CourseEditorSheetState extends State<_CourseEditorSheet> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _sksCtrl;

  String? _lecturerId;
  String? _roomId;
  final List<_ScheduleDraft> _schedules = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController();
    _nameCtrl = TextEditingController();
    _sksCtrl = TextEditingController(text: '3');
    if (widget.lecturers.length == 1) {
      _lecturerId = widget.lecturers.first.id;
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _sksCtrl.dispose();
    super.dispose();
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _addSchedule() {
    setState(() {
      _schedules.add(_ScheduleDraft(
        dayOfWeek: DateTime.now().weekday,
        start: const TimeOfDay(hour: 8, minute: 0),
        end: const TimeOfDay(hour: 10, minute: 0),
      ));
    });
  }

  Future<void> _pickTime(_ScheduleDraft draft, {required bool isStart}) async {
    final picked = await _pickTime24(context, isStart ? draft.start : draft.end);
    if (picked == null) return;
    setState(() {
      if (isStart) {
        draft.start = picked;
      } else {
        draft.end = picked;
      }
    });
  }

  Future<void> _save() async {
    final sks = int.tryParse(_sksCtrl.text.trim());
    if (sks == null) {
      setState(() => _error = 'SKS harus berupa angka.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.onSave(
        NewCourseInput(
          code: _codeCtrl.text,
          name: _nameCtrl.text,
          sks: sks,
          lecturerId: _lecturerId ?? '',
          roomId: _roomId,
          schedules: _schedules.map((d) => d.toEntity()).toList(),
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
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
              'Tambah Mata Kuliah',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _codeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: _decoration('Kode', hint: 'IF404'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _sksCtrl,
                    keyboardType: TextInputType.number,
                    decoration: _decoration('SKS'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              decoration: _decoration('Nama mata kuliah'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _lecturerId,
              isExpanded: true,
              decoration: _decoration('Dosen pengampu'),
              items: widget.lecturers
                  .map((l) => DropdownMenuItem<String>(
                        value: l.id,
                        child: Text('${l.name} (${l.identifierId})', overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _lecturerId = v),
            ),
            const SizedBox(height: 10),
            _RoomDropdown(
              rooms: widget.rooms,
              value: _roomId,
              decoration: _decoration('Ruangan kuliah'),
              onChanged: (v) => setState(() => _roomId = v),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Jadwal mingguan',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark),
                ),
                TextButton.icon(
                  onPressed: _addSchedule,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Tambah jadwal', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (_schedules.isEmpty)
              const Text(
                'Belum ada jadwal. Boleh dikosongkan dan diisi nanti.',
                style: TextStyle(fontSize: 11, color: AppColors.textGrey),
              ),
            ..._schedules.asMap().entries.map((entry) {
              final i = entry.key;
              final d = entry.value;
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<int>(
                        initialValue: d.dayOfWeek,
                        isExpanded: true,
                        decoration: _decoration('Hari'),
                        items: List.generate(
                          7,
                          (n) => DropdownMenuItem<int>(value: n + 1, child: Text(_dayNames[n])),
                        ),
                        onChanged: (v) => setState(() => d.dayOfWeek = v ?? d.dayOfWeek),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        onPressed: () => _pickTime(d, isStart: true),
                        child: Text(_fmt(d.start), style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text('-'),
                    ),
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        onPressed: () => _pickTime(d, isStart: false),
                        child: Text(_fmt(d.end), style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.badgeRed),
                      onPressed: () => setState(() => _schedules.removeAt(i)),
                    ),
                  ],
                ),
              );
            }),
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
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        'Simpan Mata Kuliah',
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

// ==========================================
// KELOLA PESERTA (BULK KRS) - BOTTOM SHEET
// ==========================================
class _EnrollmentSheet extends StatefulWidget {
  final AdminCourseEntity course;
  final List<StudentOption> students;
  final Set<String> initial;
  final List<AdminCourseEntity> otherCourses;
  final Future<Set<String>> Function(String courseId) loadCourseEnrolledIds;
  final Future<void> Function(Set<String> studentIds) onSave;

  const _EnrollmentSheet({
    required this.course,
    required this.students,
    required this.initial,
    required this.otherCourses,
    required this.loadCourseEnrolledIds,
    required this.onSave,
  });

  @override
  State<_EnrollmentSheet> createState() => _EnrollmentSheetState();
}

class _EnrollmentSheetState extends State<_EnrollmentSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final Set<String> _selected = {...widget.initial};
  late final List<String> _cohorts = KrsHelper.availableCohorts(widget.students);

  String _query = '';
  String _filter = 'semua'; // 'semua', 'terpilih', atau angkatan misal '2024'
  bool _saving = false;
  bool _copying = false;
  String? _error;
  String? _infoBanner;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<StudentOption> get _filteredStudents {
    final q = _query.trim().toLowerCase();
    return widget.students.where((st) {
      if (_filter == 'terpilih' && !_selected.contains(st.id)) return false;
      if (_filter != 'semua' && _filter != 'terpilih') {
        if (KrsHelper.extractCohort(st.identifierId) != _filter) return false;
      }
      if (q.isEmpty) return true;
      return st.name.toLowerCase().contains(q) ||
          st.identifierId.toLowerCase().contains(q);
    }).toList();
  }

  bool _allVisibleSelected(List<StudentOption> visible) =>
      visible.isNotEmpty && visible.every((s) => _selected.contains(s.id));

  void _toggleVisible(List<StudentOption> visible) {
    setState(() {
      if (_allVisibleSelected(visible)) {
        for (final s in visible) {
          _selected.remove(s.id);
        }
      } else {
        for (final s in visible) {
          _selected.add(s.id);
        }
      }
      _infoBanner = null;
    });
  }

  Future<void> _openPasteNimsDialog() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Tempel Daftar NIM',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tempel banyak NIM sekaligus dari Excel/WhatsApp (pisahkan dengan baris baru, koma, atau spasi).',
              style: TextStyle(fontSize: 11.5, color: AppColors.textGrey),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              maxLines: 5,
              autofocus: true,
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                hintText: '20240801048\n20240801248',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal', style: TextStyle(color: AppColors.textGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Centang Otomatis', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;

    final match = KrsHelper.matchStudentsByNims(widget.students, raw);
    setState(() {
      _selected.addAll(match.matchedStudentIds);
      if (match.unmatchedNims.isEmpty) {
        _infoBanner = '${match.matchedStudentIds.length} mahasiswa dari daftar NIM berhasil dicentang.';
      } else {
        final preview = match.unmatchedNims.take(3).join(', ');
        final more = match.unmatchedNims.length > 3 ? ' (+${match.unmatchedNims.length - 3} lainnya)' : '';
        _infoBanner =
            '${match.matchedStudentIds.length} cocok, ${match.unmatchedNims.length} NIM tidak ditemukan: $preview$more';
      }
    });
  }

  Future<void> _openCopyFromCourseDialog() async {
    if (widget.otherCourses.isEmpty) {
      setState(() => _infoBanner = 'Belum ada mata kuliah lain yang memiliki peserta.');
      return;
    }

    final picked = await showDialog<AdminCourseEntity>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Salin Peserta dari Matkul Lain',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: widget.otherCourses.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final c = widget.otherCourses[i];
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${c.code} • ${c.name}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${c.studentCount} mahasiswa terdaftar', style: const TextStyle(fontSize: 11)),
                trailing: const Icon(Icons.copy_all_rounded, size: 18, color: AppColors.primary),
                onTap: () => Navigator.pop(ctx, c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;

    setState(() {
      _copying = true;
      _error = null;
    });
    try {
      final ids = await widget.loadCourseEnrolledIds(picked.id);
      if (!mounted) return;
      final validIds = widget.students.map((s) => s.id).toSet();
      final added = ids.intersection(validIds);
      setState(() {
        _selected.addAll(added);
        _copying = false;
        _infoBanner = '${added.length} peserta disalin dari ${picked.code}. Tekan Simpan Peserta untuk menerapkan.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _copying = false;
        _error = 'Gagal menyalin peserta: $e';
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_selected);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Widget _filterChip(String label, String value) {
    final active = _filter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: active ? FontWeight.bold : FontWeight.w600,
          color: active ? Colors.white : AppColors.textDark,
        ),
      ),
      selected: active,
      selectedColor: AppColors.primary,
      backgroundColor: const Color(0xFFF1F5F9),
      visualDensity: VisualDensity.compact,
      side: BorderSide.none,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.88;
    final visible = _filteredStudents;
    final allVisibleChecked = _allVisibleSelected(visible);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Peserta ${widget.course.code}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
                  ),
                ),
                TextButton(
                  onPressed: (_saving || visible.isEmpty) ? null : () => _toggleVisible(visible),
                  child: Text(
                    allVisibleChecked ? 'Kosongkan (${visible.length})' : 'Pilih tampil (${visible.length})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              '${widget.course.name} • ${_selected.length} dari ${widget.students.length} mahasiswa dipilih',
              style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
          ),

          // Pencarian Nama / NIM
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Cari nama atau NIM mahasiswa...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ),

          // Tombol Aksi Massal: Tempel NIM & Salin dari Matkul Lain
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: Color(0xFFC7D2FE)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _saving ? null : _openPasteNimsDialog,
                    icon: const Icon(Icons.content_paste_go_rounded, size: 16),
                    label: const Text('Tempel NIM', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: Color(0xFFC7D2FE)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: (_saving || _copying) ? null : _openCopyFromCourseDialog,
                    icon: _copying
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.copy_all_rounded, size: 16),
                    label: const Text('Salin Matkul', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),

          // Filter Angkatan & Status Pilihan
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Row(
              children: [
                _filterChip('Semua (${widget.students.length})', 'semua'),
                const SizedBox(width: 6),
                _filterChip('Terpilih (${_selected.length})', 'terpilih'),
                for (final cohort in _cohorts) ...[
                  const SizedBox(width: 6),
                  _filterChip('Angkatan $cohort', cohort),
                ],
              ],
            ),
          ),

          if (_infoBanner != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _infoBanner!,
                  style: const TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600),
                ),
              ),
            ),

          Flexible(
            child: visible.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'Tidak ada mahasiswa yang cocok dengan filter.',
                        style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                      ),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final st = visible[i];
                      return CheckboxListTile(
                        dense: true,
                        activeColor: AppColors.primary,
                        value: _selected.contains(st.id),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                st.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (st.krsLocked)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.badgeOrange.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'KRS KUNCI',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.badgeOrange,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text('NIM ${st.identifierId}', style: const TextStyle(fontSize: 11)),
                        onChanged: _saving
                            ? null
                            : (v) => setState(() {
                                  if (v == true) {
                                    _selected.add(st.id);
                                  } else {
                                    _selected.remove(st.id);
                                  }
                                }),
                      );
                    },
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(_error!, style: const TextStyle(fontSize: 12, color: AppColors.badgeRed)),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'Simpan Peserta (${_selected.length})',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// KONTROL KUNCI KRS MAHASISWA (ADMIN)
// ==========================================
class _KrsLockSheet extends StatefulWidget {
  final List<StudentOption> initialStudents;
  final Future<void> Function(List<String> studentIds, bool locked) onSetLock;

  const _KrsLockSheet({
    required this.initialStudents,
    required this.onSetLock,
  });

  @override
  State<_KrsLockSheet> createState() => _KrsLockSheetState();
}

class _KrsLockSheetState extends State<_KrsLockSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<StudentOption> _students = List.of(widget.initialStudents);
  String _query = '';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<StudentOption> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _students;
    return _students
        .where((s) =>
            s.name.toLowerCase().contains(q) ||
            s.identifierId.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _setLock(List<String> ids, bool locked) async {
    if (ids.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSetLock(ids, locked);
      if (!mounted) return;
      final idSet = ids.toSet();
      setState(() {
        _students = _students
            .map((s) => idSet.contains(s.id) ? s.copyWith(krsLocked: locked) : s)
            .toList();
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.85;
    final visible = _filtered;
    final lockedCount = _students.where((s) => s.krsLocked).length;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Kontrol Kunci KRS Mahasiswa',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
                const SizedBox(height: 2),
                Text(
                  '$lockedCount dari ${_students.length} mahasiswa terkunci. Mahasiswa yang terkunci tidak bisa mengubah KRS sendiri sampai Anda buka kuncinya.',
                  style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Cari nama atau NIM mahasiswa...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.badgeGreen,
                      side: BorderSide(color: AppColors.badgeGreen.withValues(alpha: 0.45)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _busy ? null : () => _setLock(visible.map((s) => s.id).toList(), false),
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: const Text('Buka Semua', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.badgeOrange,
                      side: BorderSide(color: AppColors.badgeOrange.withValues(alpha: 0.45)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _busy ? null : () => _setLock(visible.map((s) => s.id).toList(), true),
                    icon: const Icon(Icons.lock_rounded, size: 16),
                    label: const Text('Kunci Semua', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(_error!, style: const TextStyle(fontSize: 11.5, color: AppColors.badgeRed)),
            ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              itemCount: visible.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final st = visible[i];
                final locked = st.krsLocked;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.name,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                            ),
                            Text(
                              'NIM ${st.identifierId} • ${locked ? 'KRS Terkunci' : 'Boleh isi/ubah KRS'}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: locked ? AppColors.badgeOrange : AppColors.badgeGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: locked ? AppColors.badgeGreen : AppColors.badgeOrange,
                          backgroundColor: (locked ? AppColors.badgeGreen : AppColors.badgeOrange)
                              .withValues(alpha: 0.12),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _busy ? null : () => _setLock([st.id], !locked),
                        icon: Icon(locked ? Icons.lock_open_rounded : Icons.lock_rounded, size: 15),
                        label: Text(
                          locked ? 'Buka Kunci' : 'Kunci',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// ATUR JADWAL MINGGUAN - BOTTOM SHEET
// ==========================================
String _fmtTimeOfDay(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay _parseTimeOfDay(String hhmm) {
  final parts = hhmm.split(':');
  return TimeOfDay(
    hour: int.tryParse(parts[0]) ?? 8,
    minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
  );
}

class _ScheduleRowEditor extends StatelessWidget {
  final _ScheduleDraft draft;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  const _ScheduleRowEditor({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.onRemove,
  });

  Future<void> _pick(BuildContext context, {required bool isStart}) async {
    final picked = await _pickTime24(context, isStart ? draft.start : draft.end);
    if (picked == null) return;
    if (isStart) {
      draft.start = picked;
    } else {
      draft.end = picked;
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<int>(
              initialValue: draft.dayOfWeek,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Hari',
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
              items: List.generate(
                7,
                (n) => DropdownMenuItem<int>(value: n + 1, child: Text(_dayNames[n])),
              ),
              onChanged: (v) {
                draft.dayOfWeek = v ?? draft.dayOfWeek;
                onChanged();
              },
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: () => _pick(context, isStart: true),
              child: Text(_fmtTimeOfDay(draft.start), style: const TextStyle(fontSize: 12)),
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Text('-')),
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: () => _pick(context, isStart: false),
              child: Text(_fmtTimeOfDay(draft.end), style: const TextStyle(fontSize: 12)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.badgeRed),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _ScheduleSheet extends StatefulWidget {
  final AdminCourseEntity course;
  final List<RoomEntity> rooms;
  final Future<void> Function(List<CourseScheduleEntity> slots, String? roomId) onSave;

  const _ScheduleSheet({required this.course, required this.rooms, required this.onSave});

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late final List<_ScheduleDraft> _drafts = widget.course.schedules
      .map((s) => _ScheduleDraft(
            dayOfWeek: s.dayOfWeek,
            start: _parseTimeOfDay(s.startTime),
            end: _parseTimeOfDay(s.endTime),
          ))
      .toList();
  late String? _roomId = widget.course.roomId;
  bool _saving = false;
  String? _error;

  void _add() {
    setState(() {
      _drafts.add(_ScheduleDraft(
        dayOfWeek: DateTime.now().weekday,
        start: const TimeOfDay(hour: 8, minute: 0),
        end: const TimeOfDay(hour: 10, minute: 0),
      ));
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_drafts.map((d) => d.toEntity()).toList(), _roomId);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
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
            Text(
              'Jadwal ${widget.course.code}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark),
            ),
            const SizedBox(height: 2),
            Text(
              widget.course.name,
              style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
            ),
            const SizedBox(height: 6),
            const Text(
              'Dosen hanya bisa membuka sesi pada hari dan jam ini (mulai 15 menit sebelum jam mulai).',
              style: TextStyle(fontSize: 11, color: AppColors.textGrey),
            ),
            const SizedBox(height: 10),
            if (widget.rooms.isNotEmpty) ...[
              _RoomDropdown(
                rooms: widget.rooms,
                value: _roomId,
                decoration: InputDecoration(
                  labelText: 'Ruangan kuliah',
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
                onChanged: (v) => setState(() => _roomId = v),
              ),
              const SizedBox(height: 4),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _saving ? null : _add,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Tambah jadwal', style: TextStyle(fontSize: 12)),
              ),
            ),
            if (_drafts.isEmpty)
              const Text(
                'Belum ada jadwal. Tanpa jadwal, dosen tidak bisa membuka sesi.',
                style: TextStyle(fontSize: 11, color: AppColors.badgeOrange),
              ),
            ..._drafts.map(
              (d) => _ScheduleRowEditor(
                key: ObjectKey(d),
                draft: d,
                onChanged: () => setState(() {}),
                onRemove: () => setState(() => _drafts.remove(d)),
              ),
            ),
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
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        'Simpan Jadwal',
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
