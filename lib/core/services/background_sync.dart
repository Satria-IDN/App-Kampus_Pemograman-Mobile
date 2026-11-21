import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';
import '../../features/student_academic/data/repositories/student_academic_repository_impl.dart';
import '../constants/supabase_constants.dart';
import 'local_notification_service.dart';
import 'session_service.dart';

const String _periodicName = 'campuspulse_periodic_sync';
const String _oneOffName = 'campuspulse_once_sync';
const String _taskName = 'campuspulse_sync';

/// Titik masuk tugas latar belakang (berjalan di isolate terpisah, aplikasi boleh tertutup).
/// Mengambil data akademik terbaru dari server, lalu memperbarui jadwal pengingat dan
/// membunyikan alarm bila kuota alpa naik.
@pragma('vm:entry-point')
void backgroundCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();

      await Supabase.initialize(
        url: SupabaseConstants.url,
        // ignore: deprecated_member_use
        anonKey: SupabaseConstants.anonKey,
      );

      final session = await SessionService.getSession();
      final userId = session['userId'];
      if (userId == null || session['role'] != 'mahasiswa') return true;
      if (SessionService.isExpired(session['loginAt'])) return true;

      final overview = await StudentAcademicRepositoryImpl().getOverview(userId);
      await LocalNotificationService.instance.syncStudent(overview, interactive: false);
      return true;
    } catch (e) {
      debugPrint('Sinkronisasi latar belakang gagal: $e');
      return false;
    }
  });
}

/// Pengecekan berkala di latar belakang (WorkManager). Hanya aktif di Android.
class BackgroundSync {
  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> init() async {
    if (!_supported) return;
    await Workmanager().initialize(backgroundCallbackDispatcher);
  }

  /// Mendaftarkan pengecekan tiap 30 menit saat ada koneksi internet.
  static Future<void> register() async {
    if (!_supported) return;
    try {
      await Workmanager().registerPeriodicTask(
        _periodicName,
        _taskName,
        frequency: const Duration(minutes: 30),
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('Pendaftaran sinkronisasi latar belakang gagal: $e');
    }
  }

  /// Menjalankan satu kali dalam hitungan detik (untuk uji dan demo).
  static Future<void> runOnce() async {
    if (!_supported) throw 'Sinkronisasi latar belakang hanya tersedia di aplikasi Android.';
    await Workmanager().registerOneOffTask(
      _oneOffName,
      _taskName,
      initialDelay: const Duration(seconds: 10),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  static Future<void> cancel() async {
    if (!_supported) return;
    try {
      await Workmanager().cancelByUniqueName(_periodicName);
      await Workmanager().cancelByUniqueName(_oneOffName);
    } catch (e) {
      debugPrint('Pembatalan sinkronisasi latar belakang gagal: $e');
    }
  }
}
