import 'package:flutter_test/flutter_test.dart';
import 'package:tugas_akhir/core/services/attendance_service.dart';
import 'package:tugas_akhir/core/services/device_identity_service.dart';
import 'package:tugas_akhir/features/session_roster/domain/entities/session_roster.dart';

void main() {
  group('DeviceIdentityService', () {
    test('hashRawId menghasilkan SHA-256 hex 64 karakter deterministik tanpa membocorkan ID asli', () {
      const rawA = 'a1b2c3d4e5f60708';
      const rawB = 'ffeeddccbbaa9988';

      final hashA1 = DeviceIdentityService.hashRawId(rawA);
      final hashA2 = DeviceIdentityService.hashRawId('  $rawA  ');
      final hashB = DeviceIdentityService.hashRawId(rawB);

      expect(hashA1.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(hashA1), isTrue);
      expect(hashA1, hashA2);
      expect(hashA1, isNot(hashB));
      expect(hashA1, isNot(contains(rawA)));
    });
  });

  group('AttendanceService Device Guard & Manual Validation', () {
    test('isDeviceAllowedForSession mengizinkan bila perangkat belum dipakai atau dipakai mahasiswa yang sama', () {
      expect(
        AttendanceService.isDeviceAllowedForSession(studentId: 'mhs1'),
        isTrue,
      );
      expect(
        AttendanceService.isDeviceAllowedForSession(
          studentId: 'mhs1',
          existingOwnerStudentId: '',
        ),
        isTrue,
      );
      expect(
        AttendanceService.isDeviceAllowedForSession(
          studentId: 'mhs1',
          existingOwnerStudentId: 'mhs1',
        ),
        isTrue,
      );
      expect(
        AttendanceService.isDeviceAllowedForSession(
          studentId: 'mhs2',
          existingOwnerStudentId: 'mhs1',
        ),
        isFalse,
      );
    });

    test('validateManualReason menolak alasan kosong/terlalu pendek dan menerima >= 5 karakter', () {
      expect(AttendanceService.validateManualReason(''), isNotNull);
      expect(AttendanceService.validateManualReason('  HP  '), isNotNull);
      expect(AttendanceService.validateManualReason('HP mati'), isNull);
      expect(AttendanceService.validateManualReason('Lupa bawa HP'), isNull);
    });
  });

  group('RosterEntry.isManual', () {
    test('membedakan presensi QR Dual-Guard dengan presensi Manual dosen', () {
      const qrEntry = RosterEntry(
        studentId: 's1',
        name: 'Satria Wijaya',
        nim: '20240801048',
        status: 'hadir',
      );
      const manualEntry = RosterEntry(
        studentId: 's2',
        name: 'Razy',
        nim: '20240801183',
        status: 'hadir',
        verificationMethod: 'manual',
        manualReason: 'HP mati / habis baterai',
      );

      expect(qrEntry.isManual, isFalse);
      expect(manualEntry.isManual, isTrue);
      expect(manualEntry.manualReason, 'HP mati / habis baterai');
    });
  });
}
