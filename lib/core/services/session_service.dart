import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SessionService {
  static const _storage = FlutterSecureStorage();
  static const _keyToken = 'auth_token';
  static const _keyUserId = 'user_id';
  static const _keyRole = 'user_role';
  static const _keyName = 'user_name';
  static const _keyLoginAt = 'login_at';

  /// Sesi otomatis berakhir setelah sekian hari sejak login.
  static const int maxAgeDays = 30;

  static Future<void> saveSession({
    required String userId,
    required String role,
    required String name,
  }) async {
    await _storage.write(key: _keyUserId, value: userId);
    await _storage.write(key: _keyRole, value: role);
    await _storage.write(key: _keyName, value: name);
    await _storage.write(key: _keyToken, value: 'token_${DateTime.now().millisecondsSinceEpoch}');
    await _storage.write(key: _keyLoginAt, value: DateTime.now().toIso8601String());
  }

  /// Memberi cap waktu pada sesi lama yang belum punya (dibuat sebelum fitur masa berlaku).
  static Future<void> stampLoginIfMissing() async {
    final existing = await _storage.read(key: _keyLoginAt);
    if (existing == null) {
      await _storage.write(key: _keyLoginAt, value: DateTime.now().toIso8601String());
    }
  }

  static bool isExpired(String? loginAtIso) {
    final loginAt = DateTime.tryParse(loginAtIso ?? '');
    if (loginAt == null) return false;
    return DateTime.now().difference(loginAt).inDays >= maxAgeDays;
  }

  static Future<Map<String, String?>> getSession() async {
    return {
      'userId': await _storage.read(key: _keyUserId),
      'role': await _storage.read(key: _keyRole),
      'name': await _storage.read(key: _keyName),
      'token': await _storage.read(key: _keyToken),
      'loginAt': await _storage.read(key: _keyLoginAt),
    };
  }

  static Future<void> clearSession() async {
    // Hapus hanya kunci sesi login agar fallback device_id tetap persisten setelah logout.
    await _storage.delete(key: _keyToken);
    await _storage.delete(key: _keyUserId);
    await _storage.delete(key: _keyRole);
    await _storage.delete(key: _keyName);
    await _storage.delete(key: _keyLoginAt);
  }
}