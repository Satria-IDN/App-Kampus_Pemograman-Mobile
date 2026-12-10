import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tugas_akhir/core/services/attendance_service.dart';
import 'package:tugas_akhir/core/utils/error_message_helper.dart';
import 'package:tugas_akhir/features/courses/domain/entities/course_admin_entities.dart';
import 'package:tugas_akhir/features/courses/domain/services/krs_helper.dart';

void main() {
  group('KrsHelper', () {
    const students = [
      StudentOption(id: 'u1', identifierId: '20240801048', name: 'Satria Wijaya'),
      StudentOption(id: 'u2', identifierId: '20240801248', name: 'Farizzi Rafli Hakim'),
      StudentOption(id: 'u3', identifierId: '20230801001', name: 'Raka Pratama'),
    ];

    test('mengambil angkatan dari 4 digit awal NIM', () {
      expect(KrsHelper.extractCohort('20240801048'), '2024');
      expect(KrsHelper.extractCohort('20230801001'), '2023');
      expect(KrsHelper.extractCohort('ADM001'), isNull);
      expect(KrsHelper.availableCohorts(students), ['2024', '2023']);
    });

    test('memecah dan mencocokkan tempelan daftar NIM massal', () {
      const raw = '20240801048, 20230801001\n20240801048; 99999999';
      final tokens = KrsHelper.parseNimTokens(raw);
      expect(tokens, ['20240801048', '20230801001', '99999999']);

      final match = KrsHelper.matchStudentsByNims(students, raw);
      expect(match.matchedStudentIds, {'u1', 'u3'});
      expect(match.unmatchedNims, ['99999999']);
    });

    test('mendeteksi bentrok jadwal antar mata kuliah terpilih', () {
      const c1 = AdminCourseEntity(
        id: 'c1',
        code: 'IF401',
        name: 'Mobile',
        sks: 3,
        schedules: [CourseScheduleEntity(dayOfWeek: 1, startTime: '08:00', endTime: '10:30')],
      );
      const c2 = AdminCourseEntity(
        id: 'c2',
        code: 'IF402',
        name: 'RPL',
        sks: 3,
        schedules: [CourseScheduleEntity(dayOfWeek: 1, startTime: '10:00', endTime: '12:00')],
      );
      const c3 = AdminCourseEntity(
        id: 'c3',
        code: 'IF403',
        name: 'AI',
        sks: 3,
        schedules: [CourseScheduleEntity(dayOfWeek: 1, startTime: '12:00', endTime: '14:00')],
      );

      final conflicts = KrsHelper.findScheduleConflicts([c1, c2, c3]);
      expect(conflicts.length, 1);
      expect(conflicts.first.courseA, 'IF401');
      expect(conflicts.first.courseB, 'IF402');
      expect(conflicts.first.dayOfWeek, 1);
    });

    test('presensi kelas reguler wajib KRS terkunci, sedangkan event tetap boleh', () {
      expect(
        AttendanceService.isClassAttendanceAllowed(sessionType: 'reguler', krsLocked: false),
        isFalse,
      );
      expect(
        AttendanceService.isClassAttendanceAllowed(sessionType: 'reguler', krsLocked: true),
        isTrue,
      );
      expect(
        AttendanceService.isClassAttendanceAllowed(sessionType: 'workshop', krsLocked: false),
        isTrue,
      );
      expect(
        AttendanceService.isClassAttendanceAllowed(sessionType: 'kuliah_tamu', krsLocked: false),
        isTrue,
      );
    });

    test('ErrorMessageHelper menyembunyikan error teknis jaringan & duplikat ID', () {
      final netMsg = ErrorMessageHelper.friendly(
        Exception("ClientException with SocketException: Failed host lookup: 'x.supabase.co'"),
      );
      expect(netMsg.toLowerCase(), contains('tidak ada koneksi internet'));
      expect(netMsg, isNot(contains('supabase.co')));

      final dupMsg = ErrorMessageHelper.friendly(
        const PostgrestException(message: 'duplicate key value', code: '23505'),
        duplicateMessage: 'NIM sudah terdaftar.',
      );
      expect(dupMsg, 'NIM sudah terdaftar.');

      expect(
        ErrorMessageHelper.friendly('Pilih minimal 1 mata kuliah.'),
        'Pilih minimal 1 mata kuliah.',
      );
    });
  });
}
