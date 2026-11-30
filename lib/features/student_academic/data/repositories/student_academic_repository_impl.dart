import '../../../dispensations/data/repositories/dispensation_repository_impl.dart';
import '../../../dispensations/domain/entities/dispensation_entity.dart';
import '../../../dispensations/domain/repositories/dispensation_repository.dart';
import '../../domain/entities/student_academic_entities.dart';
import '../../domain/repositories/student_academic_repository.dart';
import '../datasources/student_academic_remote_datasource.dart';

class StudentAcademicRepositoryImpl implements StudentAcademicRepository {
  final StudentAcademicRemoteDataSource _remote;
  final DispensationRepository _dispensations;

  StudentAcademicRepositoryImpl([
    StudentAcademicRemoteDataSource? remote,
    DispensationRepository? dispensations,
  ])  : _remote = remote ?? StudentAcademicRemoteDataSource(),
        _dispensations = dispensations ?? DispensationRepositoryImpl();

  @override
  Future<StudentOverview> getOverview(String studentId) async {
    // 1. Mata kuliah yang diambil (KRS)
    final enrollRows = await _remote.fetchEnrollments(studentId);
    final courseMaps = <Map<String, dynamic>>[];
    for (final row in enrollRows) {
      final c = row['courses'];
      if (c is Map<String, dynamic>) courseMaps.add(c);
    }
    final courseIds = courseMaps.map((c) => c['id'] as String).toList();

    // 2. Sesi dan presensi (paralel)
    final results = await Future.wait([
      _remote.fetchSessions(courseIds),
      _remote.fetchAttendance(studentId),
    ]);
    final sessions = results[0];
    final attendanceRows = results[1];

    // Dispensasi: bila tabel belum ada / gagal dimuat, dashboard tetap jalan.
    var dispensations = <DispensationEntity>[];
    try {
      dispensations = await _dispensations.getForStudent(studentId);
    } catch (_) {}

    // Tanggal dispensasi yang disetujui: kunci "matkul|tanggal" -> Izin / Sakit
    final approvedExcuse = <String, String>{
      for (final d in dispensations.where((d) => d.isApproved))
        _dayKey(d.courseId, d.absenceDate): d.typeLabel,
    };

    final attendanceBySession = <String, Map<String, dynamic>>{
      for (final a in attendanceRows)
        if (a['session_id'] != null) a['session_id'] as String: a,
    };

    // 3. Ringkasan per mata kuliah.
    //    Pertemuan dihitung dari sesi yang sudah ditutup, ditambah sesi aktif
    //    yang sudah dipresensi. Sesi aktif yang belum dipresensi belum dihitung
    //    alpa karena mahasiswa masih bisa melakukan presensi.
    final summaries = <CourseAttendanceSummary>[];
    final alpaRecords = <AttendanceRecord>[];

    for (final c in courseMaps) {
      final id = c['id'] as String;
      int meetings = 0, attended = 0, excused = 0, alpa = 0;

      for (final s in sessions.where((s) => s['course_id'] == id)) {
        final att = attendanceBySession[s['id']];
        final isActive = s['is_active'] == true;

        if (att != null) {
          meetings++;
          switch (_normalizeStatus(att['status']?.toString())) {
            case 'Hadir':
              attended++;
              break;
            case 'Izin':
            case 'Sakit':
              excused++;
              break;
            default:
              alpa++;
          }
        } else if (!isActive &&
            _normalizeType(s['session_type']?.toString()) == 'reguler' &&
            _attendeeCount(s['attendance_logs']) > 0) {
          // Sesi tertutup tanpa satu pun kehadiran dianggap tidak terlaksana (tidak dihitung).
          // Sesi sudah ditutup dan tidak ada presensi: alpa, kecuali ada
          // dispensasi disetujui untuk matkul dan tanggal sesi tersebut.
          final sessionTime = _parseTime(s['started_at'] ?? s['created_at']);
          final excuse = sessionTime == null ? null : approvedExcuse[_dayKey(id, sessionTime)];
          meetings++;
          if (excuse != null) {
            excused++;
          } else {
            alpa++;
          }
          alpaRecords.add(AttendanceRecord(
            courseName: _displayName(s, c['course_name']?.toString() ?? '-'),
            roomName: s['room_name']?.toString(),
            time: sessionTime,
            status: excuse ?? 'Alpa',
            sessionType: _normalizeType(s['session_type']?.toString()),
          ));
        }
      }

      // Kehadiran per pertemuan (untuk grafik): hanya sesi yang terlaksana
      final timeline = <MeetingStatus>[];
      for (final s in sessions.where((s) => s['course_id'] == id)) {
        final att = attendanceBySession[s['id']];
        final isActive = s['is_active'] == true;
        final isRegular = _normalizeType(s['session_type']?.toString()) == 'reguler';
        final t = _parseTime(s['started_at'] ?? s['created_at']);

        String? status;
        if (att != null) {
          status = _normalizeStatus(att['status']?.toString());
        } else if (!isActive && isRegular && _attendeeCount(s['attendance_logs']) > 0) {
          status = (t == null ? null : approvedExcuse[_dayKey(id, t)]) ?? 'Alpa';
        }
        if (status == null) continue;

        timeline.add(MeetingStatus(
          number: 0,
          time: t,
          status: status,
          isEvent: !isRegular,
          title: (s['event_title'] ?? '').toString().trim(),
        ));
      }
      timeline.sort((a, b) {
        final ta = a.time, tb = b.time;
        if (ta == null && tb == null) return 0;
        if (ta == null) return -1;
        if (tb == null) return 1;
        return ta.compareTo(tb);
      });
      var meetingNo = 0;
      final numberedTimeline = timeline
          .map((m) => MeetingStatus(
                number: m.isEvent ? 0 : ++meetingNo,
                time: m.time,
                status: m.status,
                isEvent: m.isEvent,
                title: m.title,
              ))
          .toList();

      summaries.add(CourseAttendanceSummary(
        courseId: id,
        code: c['course_code'] as String,
        name: c['course_name'] as String,
        sks: (c['sks'] as num?)?.toInt() ?? 0,
        totalMeetings: meetings,
        attended: attended,
        excused: excused,
        alpa: alpa,
        timeline: numberedTimeline,
      ));
    }

    // 4. Sesi aktif & daftar event (Workshop / Kuliah Tamu) milik mata kuliah mahasiswa
    final activeSessions = <ActiveSessionInfo>[];
    final activeByCourse = <String, String>{};
    final events = <CourseEventItem>[];

    for (final s in sessions) {
      final courseId = s['course_id'] as String?;
      if (courseId == null) continue;
      final sessionId = s['id'] as String;
      final isActive = s['is_active'] == true;
      final type = _normalizeType(s['session_type']?.toString());
      final rawTitle = (s['event_title'] ?? '').toString().trim();
      final baseCourseName = (s['course_name'] ?? '').toString();

      if (isActive) {
        activeByCourse.putIfAbsent(courseId, () => sessionId);
        activeSessions.add(ActiveSessionInfo(
          sessionId: sessionId,
          courseCode: (s['course_code'] ?? '').toString(),
          courseName: _displayName(s, ''),
          roomName: s['room_name']?.toString(),
          sessionType: type,
          eventTitle: rawTitle.isEmpty ? null : rawTitle,
        ));
      }

      if (type != 'reguler') {
        final attended = attendanceBySession.containsKey(sessionId);
        final wasHeld = isActive || attended || _attendeeCount(s['attendance_logs']) > 0;
        if (wasHeld) {
          events.add(CourseEventItem(
            sessionId: sessionId,
            courseCode: (s['course_code'] ?? '').toString(),
            courseName: baseCourseName,
            title: rawTitle.isEmpty ? baseCourseName : rawTitle,
            sessionType: type,
            roomName: s['room_name']?.toString(),
            time: _parseTime(s['started_at'] ?? s['created_at']),
            isActive: isActive,
            attended: attended,
          ));
        }
      }
    }

    // Urutkan event: yang sedang berlangsung di atas, lalu terbaru
    events.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      final ta = a.time, tb = b.time;
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });

    // 5. Jadwal mingguan
    final schedules = <ScheduleItem>[];
    for (final c in courseMaps) {
      final lecturer = c['profiles'];
      final room = c['rooms'];
      final scheds = c['course_schedules'];
      if (scheds is! List) continue;
      for (final sc in scheds) {
        if (sc is! Map<String, dynamic>) continue;
        schedules.add(ScheduleItem(
          courseId: c['id'] as String,
          courseCode: c['course_code'] as String,
          courseName: c['course_name'] as String,
          lecturerName: lecturer is Map<String, dynamic> ? lecturer['name']?.toString() : null,
          roomName: room is Map<String, dynamic> ? room['room_name']?.toString() : null,
          dayOfWeek: (sc['day_of_week'] as num).toInt(),
          startTime: _hhmm(sc['start_time']),
          endTime: _hhmm(sc['end_time']),
          activeSessionId: activeByCourse[c['id']],
        ));
      }
    }
    schedules.sort((a, b) {
      final byDay = a.dayOfWeek.compareTo(b.dayOfWeek);
      return byDay != 0 ? byDay : a.startMinutes.compareTo(b.startMinutes);
    });

    // 6. Riwayat: presensi yang tercatat + sesi tertutup yang terlewat (alpa)
    final history = <AttendanceRecord>[];
    for (final a in attendanceRows) {
      final cs = a['class_sessions'];
      history.add(AttendanceRecord(
        courseName: cs is Map<String, dynamic> ? _displayName(cs, '-') : '-',
        roomName: cs is Map<String, dynamic> ? cs['room_name']?.toString() : null,
        time: _parseTime(a['scanned_at']),
        status: _normalizeStatus(a['status']?.toString()),
        distance: (a['verified_distance'] as num?)?.toDouble(),
        sessionType: cs is Map<String, dynamic>
            ? _normalizeType(cs['session_type']?.toString())
            : 'reguler',
      ));
    }
    history.addAll(alpaRecords);
    history.sort((a, b) {
      final ta = a.time, tb = b.time;
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });

    summaries.sort((a, b) => b.alpa.compareTo(a.alpa));

    return StudentOverview(
      courses: summaries,
      schedules: schedules,
      activeSessions: activeSessions,
      events: events,
      history: history,
      dispensations: dispensations,
    );
  }

  static String _dayKey(String courseId, DateTime d) =>
      '$courseId|${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _normalizeStatus(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'hadir':
        return 'Hadir';
      case 'izin':
        return 'Izin';
      case 'sakit':
        return 'Sakit';
      default:
        return 'Alpa';
    }
  }

  /// Jumlah kehadiran pada sebuah sesi dari hasil embed `attendance_logs(count)`.
  static int _attendeeCount(dynamic embed) {
    if (embed is List && embed.isNotEmpty) {
      final first = embed.first;
      if (first is Map<String, dynamic>) return (first['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// Nama sesi: "Judul Event (Mata Kuliah)" bila event punya judul, selain itu nama matkul.
  static String _displayName(Map<String, dynamic> m, String fallbackCourse) {
    final course = (m['course_name'] ?? fallbackCourse).toString();
    final title = (m['event_title'] ?? '').toString().trim();
    return title.isEmpty ? course : '$title ($course)';
  }

  /// Menyamakan nilai lama ('Reguler', 'Tamu') dengan nilai PRD.
  static String _normalizeType(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'workshop':
        return 'workshop';
      case 'kuliah_tamu':
      case 'tamu':
        return 'kuliah_tamu';
      default:
        return 'reguler';
    }
  }

  static DateTime? _parseTime(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  static String _hhmm(dynamic value) {
    final s = (value ?? '').toString();
    return s.length >= 5 ? s.substring(0, 5) : s;
  }
}
