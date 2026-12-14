import 'package:supabase_flutter/supabase_flutter.dart';

class ActivityLogRemoteDataSource {
  final SupabaseClient _db;
  ActivityLogRemoteDataSource([SupabaseClient? db])
      : _db = db ?? Supabase.instance.client;

  Future<List<Map<String, dynamic>>> fetchSessions({int limit = 60}) async {
    final rows = await _db
        .from('class_sessions')
        .select(
          'id, course_name, room_name, session_type, is_active, started_at, '
          'created_at, ended_at, '
          'profiles!class_sessions_lecturer_id_fkey(name), attendance_logs(count)',
        )
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchRooms({int limit = 20}) async {
    final rows = await _db
        .from('rooms')
        .select('room_name, created_at')
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Mengambil catatan presensi manual oleh dosen untuk Log Audit Admin.
  /// Aman mengembalikan list kosong bila kolom audit belum dimigrasi di DB.
  Future<List<Map<String, dynamic>>> fetchManualAttendances({int limit = 30}) async {
    try {
      final rows = await _db
          .from('attendance_logs')
          .select(
            'id, scanned_at, manual_reason, recorded_by, '
            'profiles(name, identifier_id), '
            'class_sessions(course_name, room_name, lecturer_id)',
          )
          .eq('verification_method', 'manual')
          .order('scanned_at', ascending: false)
          .limit(limit);

      final list = List<Map<String, dynamic>>.from(rows);
      final recorderIds = list
          .map((r) => (r['recorded_by'] ?? (r['class_sessions'] is Map ? r['class_sessions']['lecturer_id'] : null))?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      if (recorderIds.isNotEmpty) {
        final recorderRows = await _db
            .from('profiles')
            .select('id, name')
            .inFilter('id', recorderIds);
        final namesById = {
          for (final p in recorderRows)
            if (p['id'] != null) p['id'].toString(): (p['name'] ?? '-').toString(),
        };
        for (final row in list) {
          final rid = (row['recorded_by'] ??
                  (row['class_sessions'] is Map
                      ? row['class_sessions']['lecturer_id']
                      : null))
              ?.toString();
          row['recorder_name'] = rid == null ? null : namesById[rid];
        }
      }
      return list;
    } catch (_) {
      return const [];
    }
  }
}
