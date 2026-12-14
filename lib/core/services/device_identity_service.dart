import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Menghasilkan sidik jari perangkat (hash SHA-256) secara stabil untuk
/// Device Guard agar 1 perangkat fisik tidak dipakai presensi banyak akun per sesi.
class DeviceIdentityService {
  static const _channel = MethodChannel('com.campuspulse.app/device');
  static const _storage = FlutterSecureStorage();
  static const _fallbackStorageKey = 'campuspulse_device_id';

  static String? _cachedHash;

  /// Mengubah ID mentah perangkat menjadi hash SHA-256 berawalan versi agar
  /// identitas asli perangkat tidak pernah disimpan dalam bentuk polos di database.
  static String hashRawId(String rawId) {
    final normalized = rawId.trim();
    return sha256.convert(utf8.encode('cp-dev-v1:$normalized')).toString();
  }

  /// Mengambil hash unik perangkat Android. Memakai `ANDROID_ID` native bila
  /// tersedia, lalu fallback ke ID acak persisten di Secure Storage.
  static Future<String> getDeviceHash() async {
    final cached = _cachedHash;
    if (cached != null) return cached;

    String? rawId;
    try {
      final androidId = await _channel.invokeMethod<String>('getAndroidId');
      if (androidId != null && androidId.trim().length >= 4) {
        rawId = androidId.trim();
      }
    } catch (_) {
      // Fallback bila dijalankan di luar Android (atau channel belum terdaftar)
    }

    if (rawId == null) {
      try {
        var stored = await _storage.read(key: _fallbackStorageKey);
        if (stored == null || stored.trim().length < 8) {
          stored = _generateFallbackId();
          await _storage.write(key: _fallbackStorageKey, value: stored);
        }
        rawId = stored;
      } catch (_) {
        rawId = _generateFallbackId();
      }
    }

    final hashed = hashRawId(rawId);
    _cachedHash = hashed;
    return hashed;
  }

  static String _generateFallbackId() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return base64UrlEncode(bytes);
  }
}
