import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/constants/supabase_constants.dart';
import 'core/services/background_sync.dart';
import 'core/services/local_notification_service.dart';
import 'features/auth/presentation/screens/auth_gate.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: SupabaseConstants.url,
    // ignore: deprecated_member_use
    anonKey: SupabaseConstants.anonKey,
  );

  // Notifikasi lokal tidak boleh menggagalkan aplikasi bila inisialisasinya bermasalah
  try {
    await LocalNotificationService.instance.init();
    await BackgroundSync.init();
  } catch (_) {}

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CampusPulse',
      debugShowCheckedModeBanner: false,
      // AuthGate memulihkan sesi tersimpan lalu memilih layar sesuai role.
      home: const AuthGate(),
    );
  }
}
