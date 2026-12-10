import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/session_types.dart';
import '../utils/error_message_helper.dart';

class AttendanceService {
  static const String krsUnlockedErrorMessage =
      'Presensi kelas ditolak: KRS Anda belum dikunci. '
      'Buka tab Jadwal → KRS Mandiri lalu tekan "Simpan & Kunci KRS" terlebih dahulu.';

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

  static Future<Map<String, dynamic>> submitAttendance({
    required String sessionId,
    required String? studentId,
    required double distance,
    required bool isMocked,
    String? sessionType,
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

      return {
        'success': response['success'] ?? true,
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
  /// HMAC per sesi, masa berlaku blok waktu, dan (bila sesi wajib geofence)
  /// menghitung sendiri jarak Haversine dari koordinat mentah perangkat.
  static Future<Map<String, dynamic>> submitSecureAttendance({
    required String sessionId,
    required String? studentId,
    required int timeBlock,
    required String token,
    double? latitude,
    double? longitude,
    required bool isMocked,
    String? sessionType,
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

    try {
      final response = await Supabase.instance.client.rpc(
        'record_attendance_secure',
        params: {
          'p_session_id': sessionId,
          'p_student_id': studentId,
          'p_time_block': timeBlock,
          'p_token': token,
          'p_lat': latitude,
          'p_lng': longitude,
          'p_is_mocked': isMocked,
        },
      );

      return {
        'success': response['success'] ?? true,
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