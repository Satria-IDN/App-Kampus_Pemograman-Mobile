import '../entities/course_admin_entities.dart';

/// Hasil pencocokan input tempel NIM massal terhadap daftar mahasiswa terdaftar.
class NimMatchResult {
  final Set<String> matchedStudentIds;
  final List<String> unmatchedNims;

  const NimMatchResult({
    required this.matchedStudentIds,
    required this.unmatchedNims,
  });
}

/// Informasi bentrok jadwal antara dua mata kuliah yang dipilih di KRS.
class ScheduleConflict {
  final String courseA;
  final String courseB;
  final int dayOfWeek;
  final String timeRange;

  const ScheduleConflict({
    required this.courseA,
    required this.courseB,
    required this.dayOfWeek,
    required this.timeRange,
  });
}

/// Fungsi bantu murni untuk pengelolaan KRS massal (Admin) dan KRS mandiri (Mahasiswa).
class KrsHelper {
  static const int maxSks = 24;

  static const List<String> dayNames = [
    'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
  ];

  /// Mengambil angkatan dari 4 digit awal NIM (misal "20240801048" -> "2024").
  static String? extractCohort(String nim) {
    final trimmed = nim.trim();
    if (trimmed.length < 4) return null;
    final prefix = trimmed.substring(0, 4);
    final year = int.tryParse(prefix);
    if (year == null || year < 2000 || year > 2099) return null;
    return prefix;
  }

  /// Daftar angkatan unik (urut terbaru dulu) dari sekumpulan mahasiswa.
  static List<String> availableCohorts(List<StudentOption> students) {
    final cohorts = <String>{};
    for (final s in students) {
      final c = extractCohort(s.identifierId);
      if (c != null) cohorts.add(c);
    }
    final list = cohorts.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Memecah teks tempelan daftar NIM (dipisah baris baru, koma, titik koma, tab, atau spasi).
  static List<String> parseNimTokens(String raw) {
    final parts = raw
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    // Pertahankan urutan tetapi buang duplikat
    final seen = <String>{};
    final result = <String>[];
    for (final p in parts) {
      if (seen.add(p.toLowerCase())) {
        result.add(p);
      }
    }
    return result;
  }

  /// Mencocokkan daftar NIM tempelan ke daftar mahasiswa.
  static NimMatchResult matchStudentsByNims(
    List<StudentOption> students,
    String rawInput,
  ) {
    final byNim = <String, String>{
      for (final s in students) s.identifierId.trim().toLowerCase(): s.id,
    };

    final matched = <String>{};
    final unmatched = <String>[];

    for (final token in parseNimTokens(rawInput)) {
      final id = byNim[token.toLowerCase()];
      if (id != null) {
        matched.add(id);
      } else {
        unmatched.add(token);
      }
    }

    return NimMatchResult(
      matchedStudentIds: matched,
      unmatchedNims: unmatched,
    );
  }

  /// Mendeteksi jadwal kuliah yang tumpang tindih pada daftar mata kuliah terpilih.
  static List<ScheduleConflict> findScheduleConflicts(
    List<AdminCourseEntity> selectedCourses,
  ) {
    final conflicts = <ScheduleConflict>[];
    for (var i = 0; i < selectedCourses.length; i++) {
      for (var j = i + 1; j < selectedCourses.length; j++) {
        final a = selectedCourses[i];
        final b = selectedCourses[j];
        for (final sa in a.schedules) {
          for (final sb in b.schedules) {
            if (sa.dayOfWeek != sb.dayOfWeek) continue;
            final overlaps =
                sa.startMinutes < sb.endMinutes && sb.startMinutes < sa.endMinutes;
            if (overlaps) {
              conflicts.add(ScheduleConflict(
                courseA: a.code,
                courseB: b.code,
                dayOfWeek: sa.dayOfWeek,
                timeRange: '${sa.startTime}-${sa.endTime} & ${sb.startTime}-${sb.endTime}',
              ));
            }
          }
        }
      }
    }
    return conflicts;
  }

  static String dayName(int dayOfWeek) {
    if (dayOfWeek < 1 || dayOfWeek > 7) return '-';
    return dayNames[dayOfWeek - 1];
  }
}
