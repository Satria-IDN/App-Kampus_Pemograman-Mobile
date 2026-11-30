import '../entities/lecturer_academic_entities.dart';

abstract class LecturerAcademicRepository {
  Future<LecturerOverview> getOverview(String lecturerId);

  /// Mengisi / mengubah materi sebuah pertemuan (kosong = menghapus).
  Future<void> updateSessionTopic(String sessionId, String? topic);
}
