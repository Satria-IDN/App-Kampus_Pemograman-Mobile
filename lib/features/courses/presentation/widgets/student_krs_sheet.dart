import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/error_message_helper.dart';
import '../../data/repositories/course_repository_impl.dart';
import '../../domain/entities/course_admin_entities.dart';
import '../../domain/services/krs_helper.dart';
import '../../domain/usecases/course_usecases.dart';

/// Bottom sheet Pengisian KRS Mandiri untuk Mahasiswa.
/// Begitu mahasiswa menekan "Simpan & Kunci KRS", pilihan langsung dikunci di server
/// (`krs_locked = true`) dan tidak dapat diubah sendiri sampai Admin membukanya.
class StudentKrsSheet extends StatefulWidget {
  final String studentId;

  const StudentKrsSheet({super.key, required this.studentId});

  @override
  State<StudentKrsSheet> createState() => _StudentKrsSheetState();
}

class _StudentKrsSheetState extends State<StudentKrsSheet> {
  final CourseRepositoryImpl _repo = CourseRepositoryImpl();
  late final GetStudentKrsState _getState = GetStudentKrsState(_repo);
  late final SubmitStudentKrs _submitKrs = SubmitStudentKrs(_repo);
  final TextEditingController _searchCtrl = TextEditingController();

  StudentKrsState? _state;
  Set<String> _selectedIds = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = await _getState(widget.studentId);
      if (!mounted) return;
      setState(() {
        _state = state;
        _selectedIds = {...state.enrolledCourseIds};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Gagal memuat data KRS.',
          fallback: 'Gagal memuat data KRS. Silakan coba lagi.',
        );
        _loading = false;
      });
    }
  }

  List<AdminCourseEntity> get _selectedCourses {
    final all = _state?.allCourses ?? const [];
    return all.where((c) => _selectedIds.contains(c.id)).toList();
  }

  int get _selectedSks => _selectedCourses.fold<int>(0, (sum, c) => sum + c.sks);

  List<AdminCourseEntity> get _visibleCourses {
    final all = _state?.allCourses ?? const [];
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? all
        : all.where((c) {
            return c.code.toLowerCase().contains(q) ||
                c.name.toLowerCase().contains(q) ||
                (c.lecturerName ?? '').toLowerCase().contains(q);
          }).toList();

    // Bila KRS sudah terkunci, tampilkan matkul yang diambil di urutan atas.
    if (_state?.isLocked == true) {
      filtered.sort((a, b) {
        final aTaken = _selectedIds.contains(a.id) ? 0 : 1;
        final bTaken = _selectedIds.contains(b.id) ? 0 : 1;
        if (aTaken != bTaken) return aTaken.compareTo(bTaken);
        return a.code.compareTo(b.code);
      });
    }
    return filtered;
  }

  void _toggleCourse(AdminCourseEntity course, bool? checked) {
    if (_state?.isLocked == true || _saving) return;
    if (checked == true) {
      final nextSks = _selectedSks + course.sks;
      if (nextSks > KrsHelper.maxSks) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.badgeRed,
            content: Text(
              'Melebihi batas maksimal ${KrsHelper.maxSks} SKS (akan menjadi $nextSks SKS).',
            ),
          ),
        );
        return;
      }
      setState(() => _selectedIds.add(course.id));
    } else {
      setState(() => _selectedIds.remove(course.id));
    }
  }

  Future<void> _confirmAndSubmit() async {
    if (_state?.isLocked == true || _saving) return;
    if (_selectedIds.isEmpty) {
      setState(() => _error = 'Pilih minimal 1 mata kuliah.');
      return;
    }

    final conflicts = KrsHelper.findScheduleConflicts(_selectedCourses);
    final conflictNote = conflicts.isEmpty
        ? ''
        : '\n\nPerhatian: terdeteksi ${conflicts.length} jadwal bentrok (${conflicts.first.courseA} & ${conflicts.first.courseB}).';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.lock_rounded, color: AppColors.badgeOrange, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Simpan & Kunci KRS?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Anda memilih ${_selectedIds.length} mata kuliah ($_selectedSks SKS).\n\n'
          'Setelah disimpan, KRS akan langsung DIKUNCI dan tidak dapat diubah sendiri sampai Admin membukakan akses revisi KRS.$conflictNote',
          style: const TextStyle(fontSize: 12.5, color: AppColors.textDark, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Periksa Lagi', style: TextStyle(color: AppColors.textGrey)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.lock_rounded, size: 16, color: Colors.white),
            label: const Text(
              'Simpan & Kunci',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final msg = await _submitKrs(widget.studentId, _selectedIds);
      if (!mounted) return;
      Navigator.pop(context, msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Gagal menyimpan KRS.',
          fallback: 'Gagal menyimpan KRS. Silakan coba lagi.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.88;
    final isLocked = _state?.isLocked == true;
    final conflicts = KrsHelper.findScheduleConflicts(_selectedCourses);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kartu Rencana Studi (KRS)',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isLocked
                            ? 'Status: Terkunci oleh sistem • $_selectedSks SKS aktif'
                            : 'Pilih mata kuliah semester ini • $_selectedSks / ${KrsHelper.maxSks} SKS',
                        style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isLocked
                        ? AppColors.badgeOrange.withValues(alpha: 0.14)
                        : AppColors.badgeGreen.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 13,
                        color: isLocked ? AppColors.badgeOrange : AppColors.badgeGreen,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isLocked ? 'TERKUNCI' : 'TERBUKA',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: isLocked ? AppColors.badgeOrange : AppColors.badgeGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_state == null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    _error ?? 'Gagal memuat data KRS.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: AppColors.badgeRed),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(onPressed: _load, child: const Text('Coba Lagi')),
                ],
              ),
            )
          else ...[
            if (isLocked)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lock_clock_rounded, color: AppColors.badgeOrange, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'KRS Anda sudah dikunci. Anda tidak dapat menambah atau membatalkan mata kuliah sendiri. Hubungi Admin jika perlu membuka akses revisi KRS.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textDark,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            if (!isLocked && conflicts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: AppColors.badgeRed, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Jadwal bentrok: ${conflicts.map((c) => '${c.courseA} vs ${c.courseB} (${KrsHelper.dayName(c.dayOfWeek)})').join(', ')}',
                          style: const TextStyle(fontSize: 11, color: AppColors.badgeRed, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Cari kode, nama mata kuliah, atau dosen...',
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

            Flexible(
              child: _visibleCourses.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'Tidak ada mata kuliah yang cocok.',
                          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
                      itemCount: _visibleCourses.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final c = _visibleCourses[i];
                        final checked = _selectedIds.contains(c.id);
                        final scheduleText = c.schedules.isEmpty
                            ? 'Jadwal belum diatur'
                            : c.schedules
                                .map((s) => '${KrsHelper.dayName(s.dayOfWeek)} ${s.startTime}-${s.endTime}')
                                .join(' • ');

                        return Container(
                          decoration: BoxDecoration(
                            color: checked ? const Color(0xFFEEF2FF) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: checked ? AppColors.primary : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: CheckboxListTile(
                            dense: true,
                            controlAffinity: ListTileControlAffinity.trailing,
                            activeColor: AppColors.primary,
                            value: checked,
                            onChanged: (isLocked || _saving)
                                ? null
                                : (v) => _toggleCourse(c, v),
                            title: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    c.code,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${c.sks} SKS',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textGrey,
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.name,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${c.lecturerName ?? 'Dosen belum diatur'} • ${c.roomName ?? 'Ruangan belum diatur'}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
                                  ),
                                  Text(
                                    scheduleText,
                                    style: const TextStyle(fontSize: 10.5, color: AppColors.textGrey),
                                  ),
                                ],
                              ),
                            ),
                          ),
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
                  child: isLocked
                      ? OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.badgeOrange),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.lock_rounded, color: AppColors.badgeOrange, size: 18),
                          label: const Text(
                            'KRS Terkunci (Minta Admin Buka Kunci)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.badgeOrange,
                            ),
                          ),
                        )
                      : ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _saving ? null : _confirmAndSubmit,
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.lock_rounded, color: Colors.white, size: 17),
                          label: Text(
                            'Simpan & Kunci KRS ($_selectedSks SKS)',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
