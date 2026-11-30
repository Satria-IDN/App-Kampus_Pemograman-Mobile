import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/constants/supabase_constants.dart';
import 'core/services/background_sync.dart';
import 'core/services/local_notification_service.dart';
import 'core/theme/app_colors.dart';
import 'features/auth/presentation/screens/auth_gate.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: SupabaseConstants.url,
    publishableKey: SupabaseConstants.anonKey,
  );

  // Notifikasi lokal & sinkronisasi latar belakang tidak boleh menggagalkan aplikasi bila bermasalah
  try {
    await LocalNotificationService.instance.init();
  } catch (e) {
    debugPrint('Inisialisasi notifikasi lokal gagal: $e');
  }

  try {
    await BackgroundSync.init();
  } catch (e) {
    debugPrint('Inisialisasi sinkronisasi latar belakang gagal: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CampusPulse',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
        scaffoldBackgroundColor: AppColors.background,
        useMaterial3: true,
      ),
      // AuthGate memulihkan sesi tersimpan lalu memilih layar sesuai role.
      home: const AuthGate(),
    );
  }
}
