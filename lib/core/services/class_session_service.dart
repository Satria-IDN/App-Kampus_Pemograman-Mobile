import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/courses/domain/entities/course_entity.dart';

class ClassSessionService {
  static final _supabase = Supabase.instance.client;

  /// Label kategori di UI dosen -> nilai yang disimpan (sesuai PRD).
  static const Map<String, String> _sessionTypeMap = {
    'Reguler': 'reguler',
    'Workshop': 'workshop',
    'Tamu': 'kuliah_tamu',
  };

  /// Membuka sesi baru atau mengambil sesi aktif mata kuliah ini (Dosen).
  /// Titik GPS dan radius diambil dari ruangan yang dikunci admin untuk
  /// mata kuliah tersebut. Untuk event (Workshop / Kuliah Tamu), dosen dapat
  /// mematikan [requireGeofence] bila acara berada di luar kampus / online.
  static Future<Map<String, dynamic>> getOrCreateActiveSession({
    required String? lecturerId,
    required CourseEntity course,
    required String sessionType,
    String? eventTitle,
    bool requireGeofence = true,
  }) async {
    if (lecturerId == null) {
      throw 'Data login dosen tidak ditemukan. Silakan login ulang.';
    }
    final isReguler = sessionType == 'Reguler';
    final effectiveGeo = isReguler ? true : requireGeofence;
    final room = course.room;
    if (effectiveGeo && room == null) {
      throw 'Mata kuliah ${course.code} belum memiliki ruangan. '
          'Minta admin menetapkan titik GPS ruangannya.';
    }

    final cleanTitle = (eventTitle == null || eventTitle.trim().isEmpty) ? null : eventTitle.trim();
    final dbType = _sessionTypeMap[sessionType] ?? 'reguler';

    try {
      final result = await _supabase.rpc('open_class_session', params: {
        'p_course_id': course.id,
        'p_lecturer_id': lecturerId,
        'p_session_type': dbType,
        'p_event_title': cleanTitle,
        'p_require_geofence': effectiveGeo,
      });

      final map = Map<String, dynamic>.from(result as Map);
      if (map['success'] != true) {
        throw (map['message'] ?? 'Gagal membuka sesi.').toString();
      }
      return Map<String, dynamic>.from(map['session'] as Map);
    } on PostgrestException catch (e) {
      // Fallback kompatibel bila supabase/event_location_mode.sql belum dijalankan
      final missingParam = e.code == 'PGRST202' || e.message.contains('p_require_geofence');
      if (missingParam) {
        if (!effectiveGeo) {
          throw 'Mode Event Bebas Jarak memerlukan menjalankan file '
              'supabase/event_location_mode.sql sekali di Supabase SQL Editor.';
        }
        try {
          final fallback = await _supabase.rpc('open_class_session', params: {
            'p_course_id': course.id,
            'p_lecturer_id': lecturerId,
            'p_session_type': dbType,
            'p_event_title': cleanTitle,
          });
          final map = Map<String, dynamic>.from(fallback as Map);
          if (map['success'] != true) {
            throw (map['message'] ?? 'Gagal membuka sesi.').toString();
          }
          return Map<String, dynamic>.from(map['session'] as Map);
        } on PostgrestException catch (inner) {
          throw 'Gagal membuka sesi: ${inner.message}';
        }
      }
      throw 'Gagal membuka sesi: ${e.message}';
    }
  }

  /// Menutup sesi (presensi tidak bisa lagi dicatat setelah ini).
  /// Jika [topic] diisi, jurnal/materi pertemuan ikut disimpan.
  static Future<void> endSession(String sessionId, {String? topic}) async {
    final cleanTopic = topic?.trim();
    final validTopic = (cleanTopic == null || cleanTopic.isEmpty) ? null : cleanTopic;
    await _supabase.from('class_sessions').update({
      'is_active': false,
      'ended_at': DateTime.now().toUtc().toIso8601String(),
      'topic': ?validTopic,
    }).eq('id', sessionId);
  }

  /// Rahasia token QR per sesi (hanya dosen yang memakainya untuk membuat QR).
  /// Mengembalikan null bila kolom belum ada (SQL validasi_server.sql belum dijalankan),
  /// sehingga QR memakai token lama.
  static Future<String?> getQrSecret(String sessionId) async {
    try {
      final row = await _supabase
          .from('class_sessions')
          .select('qr_secret')
          .eq('id', sessionId)
          .maybeSingle();
      final secret = row?['qr_secret']?.toString();
      return (secret == null || secret.isEmpty) ? null : secret;
    } catch (_) {
      return null;
    }
  }

  /// Mengambil koordinat target, radius, dan status wajib-geofence sesi aktif (Mahasiswa).
  static Future<Map<String, dynamic>> getSessionLocation(String sessionId) async {
    try {
      return await _supabase
          .from('class_sessions')
          .select('target_lat, target_lng, radius_meter, require_geofence, session_type')
          .eq('id', sessionId)
          .single();
    } on PostgrestException {
      final row = await _supabase
          .from('class_sessions')
          .select('target_lat, target_lng, radius_meter')
          .eq('id', sessionId)
          .single();
      return {...row, 'require_geofence': true};
    }
  }
}
