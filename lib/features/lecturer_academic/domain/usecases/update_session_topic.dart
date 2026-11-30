import '../repositories/lecturer_academic_repository.dart';

class UpdateSessionTopic {
  final LecturerAcademicRepository _repo;
  const UpdateSessionTopic(this._repo);

  Future<void> call(String sessionId, String? topic) {
    final clean = topic?.trim();
    if (clean != null && clean.length > 200) {
      throw 'Materi maksimal 200 karakter.';
    }
    return _repo.updateSessionTopic(sessionId, (clean == null || clean.isEmpty) ? null : clean);
  }
}
