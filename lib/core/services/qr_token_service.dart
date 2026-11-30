import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Token QR dinamis (Guard 1).
///
/// Dua versi payload:
///  - v2 (aman, PRD FR-15): token = HMAC-SHA256 dengan rahasia unik per sesi
///    (`class_sessions.qr_secret`). Rahasia hanya dipegang dosen; pemeriksaan
///    token dilakukan di server lewat fungsi `record_attendance_secure`.
///  - v1 (lama): hash dengan kunci tetap di aplikasi, diperiksa di perangkat.
///    Hanya dipakai bila sesi belum punya `qr_secret` (SQL validasi_server.sql
///    belum dijalankan), supaya aplikasi tidak berhenti berfungsi.
class QrTokenService {
  /// Masa berlaku satu blok token (PRD: rotasi 30 detik).
  static const int tokenTtlSeconds = 30;
  static const String secretKey = "KUNCI_RAHASIA_KAMPUS_PULSE_2026";

  /// Panjang token v2 (karakter heksadesimal). Harus sama dengan di SQL (`left(..., 12)`).
  static const int secureTokenLength = 12;

  /// Nomor blok waktu saat ini.
  static int currentBlock() =>
      DateTime.now().millisecondsSinceEpoch ~/ (tokenTtlSeconds * 1000);

  /// Sisa detik sampai blok berganti (1..tokenTtlSeconds), selaras dengan blok token.
  static int secondsRemaining() {
    final elapsed = (DateTime.now().millisecondsSinceEpoch ~/ 1000) % tokenTtlSeconds;
    return tokenTtlSeconds - elapsed;
  }

  /// Dosen: menghasilkan payload QR dinamis berbasis waktu.
  /// Bila [sessionSecret] tersedia, dipakai token HMAC per sesi (v2).
  static String generateSessionPayload(String sessionId, {String? sessionSecret}) {
    final timeBlock = currentBlock();

    if (sessionSecret != null && sessionSecret.isNotEmpty) {
      final hmac = Hmac(sha256, utf8.encode(sessionSecret));
      final token = hmac
          .convert(utf8.encode('$sessionId-$timeBlock'))
          .toString()
          .substring(0, secureTokenLength);
      return jsonEncode({
        'v': 2,
        'session_id': sessionId,
        'time_block': timeBlock,
        'token': token,
      });
    }

    final rawString = '$sessionId-$timeBlock-$secretKey';
    final token = sha256.convert(utf8.encode(rawString)).toString().substring(0, 8);

    return jsonEncode({
      'session_id': sessionId,
      'time_block': timeBlock,
      'token': token,
    });
  }

  /// Mahasiswa: apakah payload memakai token aman v2 (diperiksa server).
  static bool isSecurePayload(String rawPayload) {
    try {
      final data = jsonDecode(rawPayload);
      return data is Map && data['v'] == 2;
    } catch (_) {
      return false;
    }
  }

  /// Mahasiswa: blok waktu pada payload masih berlaku (blok sekarang atau T-1).
  /// Hanya pemeriksaan cepat agar pesan kedaluwarsa muncul seketika; keputusan
  /// akhir tetap di server untuk payload v2.
  static bool isBlockFresh(String rawPayload) {
    try {
      final data = jsonDecode(rawPayload);
      final scannedBlock = (data['time_block'] as num).toInt();
      final nowBlock = currentBlock();
      return scannedBlock == nowBlock || scannedBlock == nowBlock - 1;
    } catch (_) {
      return false;
    }
  }

  /// Mahasiswa: memvalidasi token QR lama (v1) di perangkat saat dipindai.
  static bool validateToken(String rawPayload) {
    try {
      final data = jsonDecode(rawPayload);
      final sessionId = data['session_id'];
      final scannedBlock = data['time_block'] as int;
      final scannedToken = data['token'];

      final nowBlock = currentBlock();

      // Grace period: blok sekarang atau 1 blok sebelumnya (T-1)
      if (scannedBlock != nowBlock && scannedBlock != (nowBlock - 1)) {
        return false;
      }

      final expectedRaw = '$sessionId-$scannedBlock-$secretKey';
      final expectedToken = sha256.convert(utf8.encode(expectedRaw)).toString().substring(0, 8);

      return scannedToken == expectedToken;
    } catch (_) {
      return false;
    }
  }
}
