import '../models/subject_model.dart';

abstract class SubjectRepository {
  Future<List<SubjectModel>> getAll([String? schoolId]);
  Future<void> create(SubjectModel model);
  Future<void> update(SubjectModel model);
  Future<void> delete(String id);
  Future<void> deleteMultiple(List<String> ids);
}

/// Kemampuan opsional untuk membaca mapel sekolah saat pendaftaran
/// (sebelum login, saat akses langsung tabel dibatasi RLS).
abstract interface class RegistrationSubjectRepository {
  Future<List<SubjectModel>> getForRegistration(String schoolId);
}
