import 'package:supabase_flutter/supabase_flutter.dart';

/// Mengubah exception teknis (SocketException, ClientException, PostgrestException)
/// menjadi pesan bahasa Indonesia yang ramah pengguna tanpa membocorkan URL server.
class ErrorMessageHelper {
  static bool isNetworkError(Object error) {
    final s = error.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('clientexception') ||
        s.contains('network is unreachable') ||
        s.contains('connection refused') ||
        s.contains('connection reset') ||
        s.contains('software caused connection abort') ||
        s.contains('handshakeexception') ||
        s.contains('timeout');
  }

  static bool _looksTechnical(String text) {
    final s = text.toLowerCase();
    return s.contains('exception:') ||
        s.contains('supabase.co') ||
        s.contains('http://') ||
        s.contains('https://') ||
        s.contains('os error:') ||
        s.contains('postgrestexception');
  }

  static String friendly(
    Object error, {
    String fallback = 'Terjadi kendala. Silakan coba lagi.',
    String networkMessage =
        'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi.',
    String? duplicateMessage,
  }) {
    if (isNetworkError(error)) {
      return networkMessage;
    }

    if (error is PostgrestException) {
      if (error.code == '23505') {
        return duplicateMessage ?? 'Data yang sama sudah terdaftar.';
      }
      if (error.code == '23503') {
        return 'Data ini masih terhubung dengan data lain dan tidak dapat dihapus.';
      }
      final msg = error.message.trim();
      if (msg.isNotEmpty && !_looksTechnical(msg)) {
        return msg;
      }
      return fallback;
    }

    if (error is String) {
      final msg = error.trim();
      if (msg.isNotEmpty && !_looksTechnical(msg)) {
        return msg;
      }
      return fallback;
    }

    final raw = error.toString().trim();
    if (raw.contains('23505') && duplicateMessage != null) {
      return duplicateMessage;
    }
    if (raw.isNotEmpty && !_looksTechnical(raw)) {
      return raw;
    }
    return fallback;
  }
}
