import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../features/auth/data/models/user_model.dart';
import '../../features/student_academic/domain/entities/student_academic_entities.dart';

/// Cache luring (PRD FR-14): profil dan jadwal kuliah tersimpan di perangkat
/// agar tetap terbaca saat tidak ada internet.
///
/// Memakai secure storage yang sama dengan sesi login, sehingga otomatis ikut
/// terhapus saat logout ([SessionService.clearSession] memanggil `deleteAll`).
/// Setiap cache diberi kunci id pengguna agar tidak tercampur antar akun.
class OfflineCacheService {
  static const _storage = FlutterSecureStorage();
  static const _profilePrefix = 'cache_profile_';
  static const _schedulePrefix = 'cache_schedules_';

  // ------------------------------------------------------------
  // Profil
  // ------------------------------------------------------------
  static Future<void> saveProfile(UserModel user) async {
    try {
      await _storage.write(key: '$_profilePrefix${user.id}', value: jsonEncode(user.toJson()));
    } catch (e) {
      debugPrint('Menyimpan cache profil gagal: $e');
    }
  }

  static Future<UserModel?> loadProfile(String userId) async {
    try {
      final raw = await _storage.read(key: '$_profilePrefix$userId');
      if (raw == null) return null;
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Membaca cache profil gagal: $e');
      return null;
    }
  }

  // ------------------------------------------------------------
  // Jadwal kuliah
  // ------------------------------------------------------------
  static Future<void> saveSchedules(String userId, List<ScheduleItem> schedules) async {
    try {
      final data = schedules.map((s) => s.toJson()).toList();
      await _storage.write(key: '$_schedulePrefix$userId', value: jsonEncode(data));
    } catch (e) {
      debugPrint('Menyimpan cache jadwal gagal: $e');
    }
  }

  /// Mengembalikan null bila belum pernah ada cache (berbeda dengan daftar kosong).
  static Future<List<ScheduleItem>?> loadSchedules(String userId) async {
    try {
      final raw = await _storage.read(key: '$_schedulePrefix$userId');
      if (raw == null) return null;
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('Membaca cache jadwal gagal: $e');
      return null;
    }
  }
}
