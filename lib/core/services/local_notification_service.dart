import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../../features/student_academic/domain/entities/student_academic_entities.dart';

/// Notifikasi lokal tanpa server cloud (PRD FR-09), memakai AlarmManager Android.
///  - Pengingat 15 menit sebelum kuliah, berulang tiap pekan.
///  - Alarm prioritas tinggi saat kuota alpa sebuah matkul mencapai 2 kali,
///    ditambah pengingat harian pukul 07.00 WIB selama masih kritis.
/// Jadwal disimpan di sistem Android, jadi tetap berbunyi saat aplikasi ditutup total.
class LocalNotificationService {
  LocalNotificationService._();
  static final LocalNotificationService instance = LocalNotificationService._();

  static const int reminderLeadMinutes = 15;
  static const List<int> reminderLeadOptions = [15, 30, 60, 120];

  static const String _classChannelId = 'class_reminder';
  static const String _alpaChannelId = 'alpa_alert';
  static const int _alpaDailyId = 9001;
  static const int _testId = 9999;
  static const String _markerPrefix = 'alpa_notified_';
  static const String _leadMinutesKey = 'reminder_lead_minutes';

  static String formatLeadMinutes(int minutes) {
    if (minutes >= 60 && minutes % 60 == 0) {
      return '${minutes ~/ 60} jam';
    }
    return '$minutes menit';
  }

  /// Jeda pengingat kuliah pilihan mahasiswa (bawaan 15 menit sesuai PRD).
  Future<int> getReminderLeadMinutes() async {
    try {
      final raw = await _storage.read(key: _leadMinutesKey);
      final parsed = int.tryParse(raw ?? '');
      if (parsed != null && reminderLeadOptions.contains(parsed)) return parsed;
    } catch (_) {}
    return reminderLeadMinutes;
  }

  Future<void> setReminderLeadMinutes(int minutes) async {
    if (!reminderLeadOptions.contains(minutes)) return;
    await _storage.write(key: _leadMinutesKey, value: '$minutes');
  }

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  bool _initialized = false;

  /// Notifikasi lokal hanya diaktifkan di Android (bukan web / platform lain).
  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    if (!isSupported || _initialized) return;

    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));

    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );

    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _classChannelId,
        'Pengingat Kuliah',
        description: 'Pengingat sebelum kuliah dimulai',
        importance: Importance.high,
      ),
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _alpaChannelId,
        'Peringatan Alpa',
        description: 'Peringatan saat kuota alpa hampir habis',
        importance: Importance.max,
      ),
    );

    _initialized = true;
  }

  /// Meminta izin notifikasi (Android 13+). Mengembalikan true bila diizinkan.
  Future<bool> requestPermissions() async {
    if (!isSupported) return false;
    await init();
    final granted = await _android?.requestNotificationsPermission();
    return granted ?? false;
  }

  Future<AndroidScheduleMode> _scheduleMode() async {
    final canExact = await _android?.canScheduleExactNotifications() ?? false;
    return canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  AndroidNotificationDetails _classDetails() => const AndroidNotificationDetails(
        _classChannelId,
        'Pengingat Kuliah',
        channelDescription: 'Pengingat sebelum kuliah dimulai',
        importance: Importance.high,
        priority: Priority.high,
      );

  AndroidNotificationDetails _alpaDetails(String body) => AndroidNotificationDetails(
        _alpaChannelId,
        'Peringatan Alpa',
        channelDescription: 'Peringatan saat kuota alpa hampir habis',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        styleInformation: BigTextStyleInformation(body),
        ticker: 'Peringatan kuota alpa',
      );

  /// Menyelaraskan semua jadwal notifikasi dengan data akademik terbaru mahasiswa.
  /// Dipanggil saat dasbor memuat data ([interactive] = true) dan oleh tugas latar
  /// belakang saat aplikasi tertutup ([interactive] = false, tanpa meminta izin).
  /// Kegagalan tidak mengganggu aplikasi.
  Future<void> syncStudent(StudentOverview overview, {bool interactive = true}) async {
    if (!isSupported) return;
    try {
      await init();

      final enabled = interactive
          ? await requestPermissions()
          : (await _android?.areNotificationsEnabled() ?? false);
      if (!enabled) return;

      await _cancelManagedPending();
      await _scheduleClassReminders(overview.schedules);
      await _handleAlpa(overview.courses);
    } catch (e) {
      debugPrint('Sinkronisasi notifikasi gagal: $e');
    }
  }

  /// Membatalkan hanya jadwal yang dikelola sinkronisasi (pengingat kuliah dan
  /// pengingat harian alpa). Notifikasi yang sedang tampil di bilah tidak ikut terhapus.
  Future<void> _cancelManagedPending() async {
    final pending = await _plugin.pendingNotificationRequests();
    for (final p in pending) {
      final managed = (p.id >= 100 && p.id < 3000) || p.id == _alpaDailyId;
      if (managed) await _plugin.cancel(p.id);
    }
  }

  /// Membatalkan semua notifikasi terjadwal (dipakai saat logout).
  Future<void> cancelAll() async {
    if (!isSupported) return;
    try {
      await init();
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('Pembatalan notifikasi gagal: $e');
    }
  }

  // ------------------------------------------------------------
  // Pengingat kuliah mingguan
  // ------------------------------------------------------------
  Future<void> _scheduleClassReminders(List<ScheduleItem> schedules) async {
    final mode = await _scheduleMode();
    final leadMinutes = await getReminderLeadMinutes();
    final leadText = formatLeadMinutes(leadMinutes);
    var id = 100;

    for (final s in schedules) {
      // Waktu pengingat = jam mulai - jeda pilihan (bisa jatuh ke hari sebelumnya)
      var day = s.dayOfWeek;
      var minutes = s.startMinutes - leadMinutes;
      if (minutes < 0) {
        minutes += 24 * 60;
        day = day == 1 ? 7 : day - 1;
      }

      await _plugin.zonedSchedule(
        id++,
        'Kuliah $leadText lagi',
        '${s.courseName} • ${s.roomName ?? 'ruangan belum diatur'} • mulai ${s.startTime} WIB',
        _nextOccurrence(day, minutes),
        NotificationDetails(android: _classDetails()),
        androidScheduleMode: mode,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      );
    }
  }

  /// Kemunculan berikutnya dari hari (1 = Senin ... 7 = Minggu) dan menit-dalam-hari, zona WIB.
  tz.TZDateTime _nextOccurrence(int isoWeekday, int minutesOfDay) {
    final now = tz.TZDateTime.now(tz.local);
    var candidate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      minutesOfDay ~/ 60,
      minutesOfDay % 60,
    );
    while (candidate.weekday != isoWeekday || !candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 1));
    }
    return candidate;
  }

  // ------------------------------------------------------------
  // Alarm bahaya alpa
  // ------------------------------------------------------------
  Future<void> _handleAlpa(List<CourseAttendanceSummary> courses) async {
    final critical = courses.where((c) => c.alpa >= 2).toList();

    // Alarm langsung hanya saat tingkat alpa naik (tidak diulang tiap membuka aplikasi)
    for (final c in courses) {
      final key = '$_markerPrefix${c.courseId}';
      final lastRaw = await _storage.read(key: key);
      final last = int.tryParse(lastRaw ?? '') ?? 0;

      if (c.alpa >= 2 && c.alpa > last) {
        final body = _alpaMessage(c);
        await _plugin.show(
          3000 + (c.courseId.hashCode & 0xffff),
          'Peringatan Kuota Alpa',
          body,
          NotificationDetails(android: _alpaDetails(body)),
        );
        await _storage.write(key: key, value: '${c.alpa}');
      } else if (c.alpa < last) {
        // Alpa turun (dispensasi disetujui, data uji dibersihkan): penanda ikut turun
        // agar alarm bisa berbunyi lagi bila alpa naik kembali.
        await _storage.write(key: key, value: '${c.alpa}');
      }
    }

    // Pengingat harian selama masih ada matkul kritis
    if (critical.isNotEmpty) {
      final body = critical.map(_alpaMessage).join('\n');
      final mode = await _scheduleMode();
      await _plugin.zonedSchedule(
        _alpaDailyId,
        'Peringatan Kuota Alpa',
        body,
        _nextOccurrence(DateTime.now().weekday, 7 * 60),
        NotificationDetails(android: _alpaDetails(body)),
        androidScheduleMode: mode,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  String _alpaMessage(CourseAttendanceSummary c) {
    if (c.isBlocked) {
      return '${c.name}: alpa ${c.alpa} kali. Batas tercapai (tercekal UAS).';
    }
    return '${c.name}: alpa ${c.alpa} kali. Sisa ${c.remainingAlpa} kali sebelum pencekalan UAS.';
  }

  // ------------------------------------------------------------
  // Presensi ditolak karena di luar radius
  // ------------------------------------------------------------
  static String formatDistance(double meters) {
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(2)} km';
    return '${meters.toStringAsFixed(0)} m';
  }

  /// Notifikasi sistem saat pemindaian QR ditolak karena posisi terlalu jauh.
  /// Gagal diam-diam bila notifikasi tidak diizinkan atau bukan Android.
  Future<void> showOutOfRange({required double distance, required double radius}) async {
    if (!isSupported) return;
    try {
      await init();
      final enabled = await _android?.areNotificationsEnabled() ?? false;
      if (!enabled) return;

      final over = distance - radius;
      await _plugin.show(
        9100,
        'Presensi ditolak: di luar radius',
        'Jarak Anda ${formatDistance(distance)}, batas ${formatDistance(radius)} '
            '(kurang ${formatDistance(over < 0 ? 0 : over)}). Dekati kelas lalu pindai ulang.',
        NotificationDetails(android: _classDetails()),
      );
    } catch (e) {
      debugPrint('Notifikasi di luar radius gagal: $e');
    }
  }

  // ------------------------------------------------------------
  // Uji notifikasi (untuk pengecekan dan demo)
  // ------------------------------------------------------------
  Future<void> showTest() async {
    if (!isSupported) throw 'Notifikasi hanya tersedia di aplikasi Android.';
    final granted = await requestPermissions();
    if (!granted) {
      throw 'Izin notifikasi ditolak. Aktifkan di Pengaturan > Aplikasi > CampusPulse > Notifikasi.';
    }
    await _plugin.show(
      _testId,
      'Uji notifikasi CampusPulse',
      'Notifikasi lokal berfungsi.',
      NotificationDetails(android: _classDetails()),
    );
  }

  /// Menjadwalkan notifikasi uji. Tutup aplikasi sepenuhnya untuk membuktikan
  /// notifikasi tetap berbunyi saat aplikasi tidak berjalan.
  Future<void> scheduleTest(Duration delay) async {
    if (!isSupported) throw 'Notifikasi hanya tersedia di aplikasi Android.';
    final granted = await requestPermissions();
    if (!granted) {
      throw 'Izin notifikasi ditolak. Aktifkan di Pengaturan > Aplikasi > CampusPulse > Notifikasi.';
    }
    final mode = await _scheduleMode();
    await _plugin.zonedSchedule(
      _testId + 1,
      'Uji notifikasi terjadwal',
      'Berbunyi walau aplikasi ditutup total.',
      tz.TZDateTime.now(tz.local).add(delay),
      NotificationDetails(android: _classDetails()),
      androidScheduleMode: mode,
    );
  }
}
