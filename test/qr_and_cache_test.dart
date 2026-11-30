import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/core/services/qr_token_service.dart';
import 'package:tugas_akhir/features/auth/data/models/user_model.dart';
import 'package:tugas_akhir/features/student_academic/domain/entities/student_academic_entities.dart';

void main() {
  group('QrTokenService', () {
    test('payload v1 (token lama) valid dan tidak memakai penanda v2', () {
      final payload = QrTokenService.generateSessionPayload('sesi-1');
      expect(QrTokenService.isSecurePayload(payload), isFalse);
      expect(QrTokenService.validateToken(payload), isTrue);
    });

    test('payload v2 memakai HMAC per sesi dan blok masih segar', () {
      final payload = QrTokenService.generateSessionPayload('sesi-1', sessionSecret: 'rahasia-a');
      final data = jsonDecode(payload) as Map<String, dynamic>;

      expect(QrTokenService.isSecurePayload(payload), isTrue);
      expect(QrTokenService.isBlockFresh(payload), isTrue);
      expect((data['token'] as String).length, QrTokenService.secureTokenLength);
    });

    test('rahasia berbeda menghasilkan token berbeda', () {
      final a = jsonDecode(QrTokenService.generateSessionPayload('sesi-1', sessionSecret: 'rahasia-a'));
      final b = jsonDecode(QrTokenService.generateSessionPayload('sesi-1', sessionSecret: 'rahasia-b'));
      expect(a['token'], isNot(b['token']));
    });

    test('blok kedaluwarsa ditolak', () {
      final old = jsonEncode({
        'v': 2,
        'session_id': 'sesi-1',
        'time_block': QrTokenService.currentBlock() - 5,
        'token': 'abcdefabcdef',
      });
      expect(QrTokenService.isBlockFresh(old), isFalse);
    });
  });

  group('Cache luring (FR-14)', () {
    test('ScheduleItem bolak-balik lewat JSON', () {
      const item = ScheduleItem(
        courseId: 'c1',
        courseCode: 'IF101',
        courseName: 'Pemrograman Mobile',
        lecturerName: 'Dr. Budi',
        roomName: 'Lab 301',
        dayOfWeek: 3,
        startTime: '08:00',
        endTime: '10:30',
        activeSessionId: 'tidak-disimpan',
      );
      final restored = ScheduleItem.fromJson(jsonDecode(jsonEncode(item.toJson())));

      expect(restored.courseCode, 'IF101');
      expect(restored.roomName, 'Lab 301');
      expect(restored.dayOfWeek, 3);
      expect(restored.startMinutes, 8 * 60);
      expect(restored.activeSessionId, isNull);
    });

    test('UserModel bolak-balik lewat JSON', () {
      final user = UserModel(
        id: 'u1',
        identifierId: '2301001',
        name: 'Satria',
        role: 'mahasiswa',
        ipk: 3.75,
        sksTotal: 90,
      );
      final restored = UserModel.fromJson(jsonDecode(jsonEncode(user.toJson())));

      expect(restored.identifierId, '2301001');
      expect(restored.ipk, 3.75);
      expect(restored.sksTotal, 90);
    });
  });
}
