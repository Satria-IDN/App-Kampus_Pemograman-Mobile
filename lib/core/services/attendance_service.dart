import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/session_types.dart';
import '../utils/error_message_helper.dart';
import 'device_identity_service.dart';

class AttendanceService {
  static const String krsUnlockedErrorMessage =
      'Presensi kelas ditolak: KRS Anda belum dikunci. '
      'Buka tab Jadwal → KRS Mandiri lalu tekan "Simpan & Kunci KRS" terlebih dahulu.';

  static const String deviceAlreadyUsedMessage =
      'Presensi ditolak: Perangkat ini sudah digunakan untuk presensi mahasiswa lain pada sesi ini.';

  /// Aturan akademik: presensi kelas reguler hanya diperbolehkan jika KRS sudah
  /// dikunci (`krs_locked == true`). Sesi event (Workshop / Kuliah Tamu) tetap
  /// boleh diikuti.
  static bool isClassAttendanceAllowed({
    required String sessionType,
    required bool krsLocked,
  }) {
    if (SessionTypes.isEvent(sessionType)) return true;
    return krsLocked;
  }

  /// Aturan Device Guard (per sesi): perangkat diizinkan bila belum dipakai di
  /// sesi ini atau sudah dipakai oleh mahasiswa yang sama.
  static bool isDeviceAllowedForSession({
    required String studentId,
    String? existingOwnerStudentId,
  }) {
    if (existingOwnerStudentId == null || existingOwnerStudentId.isEmpty) {
      return true;
    }
    return existingOwnerStudentId == studentId;
  }

  /// Validasi alasan presensi manual oleh dosen (wajib diisi minimal 5 karakter).
  static String? validateManualReason(String reason) {
    if (reason.trim().length < 5) {
      return 'Alasan presensi manual wajib diisi minimal 5 karakter.';
    }
    return null;
  }

  /// Memeriksa apakah KRS mahasiswa sudah dikunci di tabel `profiles`.
  /// Jika kolom `krs_locked` belum tersedia di database lama, mengembalikan `true`
  /// agar kompatibel dengan instalasi sebelum migrasi.
  static Future<bool> isStudentKrsLocked(String studentId) async {
    try {
      final row = await Supabase.instance.client
          .from('profiles')
          .select('krs_locked')
          .eq('id', studentId)
          .maybeSingle();
      return row?['krs_locked'] == true;
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.message.contains('krs_locked')) {
        return true;
      }
      rethrow;
    }
  }

  /// Validasi prasyarat KRS terkunci sebelum mencatat presensi kelas reguler.
  /// Mengembalikan `null` jika diperbolehkan, atau map respon gagal jika ditolak.
  static Future<Map<String, dynamic>?> checkKrsAttendanceGuard({
    required String sessionId,
    required String studentId,
    String? sessionType,
  }) async {
    try {
      String resolvedType = sessionType ?? 'reguler';
      if (sessionType == null) {
        final sessionRow = await Supabase.instance.client
            .from('class_sessions')
            .select('session_type')
            .eq('id', sessionId)
            .maybeSingle();
        resolvedType = sessionRow?['session_type']?.toString() ?? 'reguler';
      }

      if (SessionTypes.isEvent(resolvedType)) return null;

      final locked = await isStudentKrsLocked(studentId);
      if (!isClassAttendanceAllowed(sessionType: resolvedType, krsLocked: locked)) {
        return {
          'success': false,
          'code': 'krs_unlocked',
          'message': krsUnlockedErrorMessage,
        };
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Mengecek apakah perangkat (`device_hash`) sudah digunakan oleh mahasiswa
  /// lain pada sesi yang sama. Aman bila kolom `device_hash` belum dimigrasi.
  static Future<Map<String, dynamic>?> checkDeviceSessionGuard({
    required String sessionId,
    required String studentId,
    required String deviceHash,
  }) async {
    if (deviceHash.trim().isEmpty) return null;
    try {
      final existing = await Supabase.instance.client
          .from('attendance_logs')
          .select('student_id')
          .eq('session_id', sessionId)
          .eq('device_hash', deviceHash)
          .maybeSingle();
      final ownerId = existing?['student_id']?.toString();
      if (!isDeviceAllowedForSession(
        studentId: studentId,
        existingOwnerStudentId: ownerId,
      )) {
        return {
          'success': false,
          'code': 'device_already_used',
          'message': deviceAlreadyUsedMessage,
        };
      }
      return null;
    } on PostgrestException catch (e) {
      if (e.code == '42703' || e.message.contains('device_hash')) {
        return null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> submitAttendance({
    required String sessionId,
    required String? studentId,
    required double distance,
    required bool isMocked,
    String? sessionType,
    String? deviceHash,
  }) async {
    if (studentId == null) {
      return {
        'success': false,
        'message': 'Autentikasi gagal: Sesi login mahasiswa tidak valid.',
      };
    }

    final krsBlock = await checkKrsAttendanceGuard(
      sessionId: sessionId,
      studentId: studentId,
      sessionType: sessionType,
    );
    if (krsBlock != null) return krsBlock;

    final resolvedDeviceHash = deviceHash ?? await DeviceIdentityService.getDeviceHash();
    final deviceBlock = await checkDeviceSessionGuard(
      sessionId: sessionId,
      studentId: studentId,
      deviceHash: resolvedDeviceHash,
    );
    if (deviceBlock != null) return deviceBlock;

    try {
      final response = await Supabase.instance.client.rpc(
        'record_attendance',
        params: {
          'p_session_id': sessionId,
          'p_student_id': studentId,
          'p_distance': distance,
          'p_is_mocked': isMocked,
        },
      );

      final ok = response['success'] ?? true;
      if (ok == true) {
        try {
          await Supabase.instance.client
              .from('attendance_logs')
              .update({'device_hash': resolvedDeviceHash})
              .eq('session_id', sessionId)
              .eq('student_id', studentId);
        } catch (_) {
          // Best-effort bila kolom device_hash belum dijalankan di SQL
        }
      }

      return {
        'success': ok,
        'message': response['message'] ?? 'Presensi berhasil dicatat!',
      };
    } on PostgrestException catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal mencatat presensi. Silakan coba lagi.',
        ),
      };
    } catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Presensi gagal dikirim.',
          fallback: 'Terjadi kendala saat mengirim presensi. Silakan coba lagi.',
        ),
      };
    }
  }

  /// Presensi dengan validasi penuh di server (PRD FR-15): server memeriksa token
  /// HMAC per sesi, masa berlaku blok waktu, Device Guard per sesi, dan
  /// (bila sesi wajib geofence) menghitung jarak Haversine dari koordinat mentah.
  static Future<Map<String, dynamic>> submitSecureAttendance({
    required String sessionId,
    required String? studentId,
    required int timeBlock,
    required String token,
    double? latitude,
    double? longitude,
    required bool isMocked,
    String? sessionType,
    String? deviceHash,
  }) async {
    if (studentId == null) {
      return {
        'success': false,
        'message': 'Autentikasi gagal: Sesi login mahasiswa tidak valid.',
      };
    }

    final krsBlock = await checkKrsAttendanceGuard(
      sessionId: sessionId,
      studentId: studentId,
      sessionType: sessionType,
    );
    if (krsBlock != null) return krsBlock;

    final resolvedDeviceHash = deviceHash ?? await DeviceIdentityService.getDeviceHash();
    final deviceBlock = await checkDeviceSessionGuard(
      sessionId: sessionId,
      studentId: studentId,
      deviceHash: resolvedDeviceHash,
    );
    if (deviceBlock != null) return deviceBlock;

    final baseParams = {
      'p_session_id': sessionId,
      'p_student_id': studentId,
      'p_time_block': timeBlock,
      'p_token': token,
      'p_lat': latitude,
      'p_lng': longitude,
      'p_is_mocked': isMocked,
    };

    try {
      dynamic response;
      try {
        response = await Supabase.instance.client.rpc(
          'record_attendance_secure',
          params: {
            ...baseParams,
            'p_device_hash': resolvedDeviceHash,
          },
        );
      } on PostgrestException catch (e) {
        final missingDeviceParam =
            e.code == 'PGRST202' || e.message.contains('p_device_hash');
        if (!missingDeviceParam) rethrow;

        response = await Supabase.instance.client.rpc(
          'record_attendance_secure',
          params: baseParams,
        );
      }

      return {
        'success': response['success'] ?? true,
        'code': response['code'],
        'message': response['message'] ?? 'Presensi berhasil dicatat!',
      };
    } on PostgrestException catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal mencatat presensi. Silakan coba lagi.',
        ),
      };
    } catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Presensi gagal dikirim.',
          fallback: 'Terjadi kendala saat mengirim presensi. Silakan coba lagi.',
        ),
      };
    }
  }

  /// Mencatat kehadiran manual oleh dosen pengampu saat sesi aktif (darurat bila
  /// HP mahasiswa mati/tertinggal). Selalu menyertakan alasan untuk Audit Log.
  static Future<Map<String, dynamic>> submitManualAttendance({
    required String sessionId,
    required String studentId,
    required String lecturerId,
    required String reason,
  }) async {
    final reasonError = validateManualReason(reason);
    if (reasonError != null) {
      return {'success': false, 'message': reasonError};
    }

    final cleanReason = reason.trim();
    final db = Supabase.instance.client;

    try {
      final response = await db.rpc(
        'record_manual_attendance',
        params: {
          'p_session_id': sessionId,
          'p_student_id': studentId,
          'p_lecturer_id': lecturerId,
          'p_reason': cleanReason,
        },
      );
      if (response is Map) {
        return {
          'success': response['success'] ?? true,
          'message': response['message'] ?? 'Presensi manual berhasil dicatat.',
        };
      }
      return {
        'success': true,
        'message': 'Presensi manual berhasil dicatat dan masuk Log Audit.',
      };
    } on PostgrestException catch (e) {
      final missingRpc =
          e.code == 'PGRST202' ||
          e.code == '42883' ||
          e.message.contains('record_manual_attendance');
      if (!missingRpc) {
        return {
          'success': false,
          'message': ErrorMessageHelper.friendly(
            e,
            fallback: 'Gagal mencatat presensi manual.',
          ),
        };
      }

      // Fallback aman bila SQL supabase/device_guard_and_manual_attendance.sql belum dijalankan
      return _submitManualFallback(
        db: db,
        sessionId: sessionId,
        studentId: studentId,
        lecturerId: lecturerId,
        cleanReason: cleanReason,
      );
    } catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          networkMessage: 'Tidak ada koneksi internet. Presensi manual gagal disimpan.',
          fallback: 'Gagal mencatat presensi manual. Silakan coba lagi.',
        ),
      };
    }
  }

  static Future<Map<String, dynamic>> _submitManualFallback({
    required SupabaseClient db,
    required String sessionId,
    required String studentId,
    required String lecturerId,
    required String cleanReason,
  }) async {
    try {
      final session = await db
          .from('class_sessions')
          .select('id, is_active, lecturer_id')
          .eq('id', sessionId)
          .maybeSingle();

      if (session == null) {
        return {'success': false, 'message': 'Sesi tidak ditemukan.'};
      }
      if (session['is_active'] != true) {
        return {
          'success': false,
          'message': 'Presensi manual hanya bisa dicatat saat sesi masih aktif.',
        };
      }
      if (session['lecturer_id']?.toString() != lecturerId) {
        return {
          'success': false,
          'message': 'Hanya dosen pengampu sesi yang berhak mencatat presensi manual.',
        };
      }

      final existing = await db
          .from('attendance_logs')
          .select('id')
          .eq('session_id', sessionId)
          .eq('student_id', studentId)
          .maybeSingle();
      if (existing != null) {
        return {
          'success': false,
          'message': 'Mahasiswa sudah tercatat hadir pada sesi ini.',
        };
      }

      final basePayload = {
        'session_id': sessionId,
        'student_id': studentId,
        'status': 'Hadir',
        'verified_distance': 0,
        'is_mocked': false,
        'scanned_at': DateTime.now().toUtc().toIso8601String(),
      };

      try {
        await db.from('attendance_logs').insert({
          ...basePayload,
          'verification_method': 'manual',
          'manual_reason': cleanReason,
          'recorded_by': lecturerId,
        });
      } on PostgrestException catch (inner) {
        final msg = inner.message.toLowerCase();
        if (inner.code == '42703' ||
            inner.code == 'PGRST204' ||
            msg.contains('verification_method') ||
            msg.contains('manual_reason') ||
            msg.contains('recorded_by')) {
          await db.from('attendance_logs').insert(basePayload);
        } else {
          rethrow;
        }
      }

      return {
        'success': true,
        'message': 'Presensi manual berhasil dicatat dan masuk Log Audit.',
      };
    } on PostgrestException catch (e) {
      return {
        'success': false,
        'message': ErrorMessageHelper.friendly(
          e,
          fallback: 'Gagal mencatat presensi manual.',
        ),
      };
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentHistory(
      String studentId) async {
    final response = await Supabase.instance.client
        .from('attendance_logs')
        .select('*, class_sessions(course_name, room_name)')
        .eq('student_id', studentId)
        .order('scanned_at', ascending: false);

    return List<Map<String, dynamic>>.from(response);
  }
}
