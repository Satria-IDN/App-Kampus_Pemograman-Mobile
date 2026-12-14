/// Satu baris daftar kehadiran sebuah sesi.
/// status: hadir | izin | sakit | belum (sesi masih aktif) | alpa (sesi sudah ditutup)
class RosterEntry {
  final String studentId;
  final String name;
  final String nim;
  final String status;
  final DateTime? scannedAt;
  final double? distance;
  final bool enrolled; // false = hadir tetapi tidak terdaftar di KRS matkul ini
  final String verificationMethod; // qr_dual_guard | qr_event_free | manual
  final String? manualReason;

  const RosterEntry({
    required this.studentId,
    required this.name,
    required this.nim,
    required this.status,
    this.scannedAt,
    this.distance,
    this.enrolled = true,
    this.verificationMethod = 'qr_dual_guard',
    this.manualReason,
  });

  bool get isPresent => status == 'hadir';
  bool get isExcused => status == 'izin' || status == 'sakit';
  bool get isAbsent => status == 'belum' || status == 'alpa';
  bool get isManual => verificationMethod == 'manual';
}

/// Daftar kehadiran lengkap satu sesi.
class SessionRoster {
  final String sessionId;
  final String courseName;
  final String sessionType; // reguler | workshop | kuliah_tamu
  final bool isActive;
  final bool held; // false = sesi tertutup tanpa satu pun kehadiran (tidak dihitung)
  final DateTime? startedAt;
  final List<RosterEntry> entries;

  const SessionRoster({
    required this.sessionId,
    required this.courseName,
    this.sessionType = 'reguler',
    this.held = true,
    required this.isActive,
    this.startedAt,
    required this.entries,
  });

  bool get isEvent => sessionType != 'reguler';

  int get presentCount => entries.where((e) => e.isPresent).length;
  int get excusedCount => entries.where((e) => e.isExcused).length;
  int get absentCount => entries.where((e) => e.isAbsent).length;
}
