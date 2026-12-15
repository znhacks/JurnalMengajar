import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/journal_model.dart';
import 'journal_repository.dart';
import '../core/constants/supabase_constants.dart';
import '../core/constants/teacher_roles.dart';
import '../core/utils/image_compressor.dart';
import '../core/utils/helper.dart';
import '../core/services/cache_service.dart';
import '../core/utils/network_resilience.dart';

const _uuid = Uuid();

/// Dilempar ketika update dijalankan tetapi tidak ada baris yang cocok di
/// server (mis. jurnal yang dibuat offline dan diedit sebelum sempat sinkron).
class JournalNotFoundException implements Exception {
  final String journalId;

  const JournalNotFoundException(this.journalId);

  @override
  String toString() => 'Jurnal $journalId tidak ditemukan di server.';
}

class SupabaseJournalRepository implements JournalRepository {
  final SupabaseClient _supabase;

  SupabaseJournalRepository(this._supabase);

  Future<void> _guardJournalWrite({String? schoolId}) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null || userId.isEmpty) return;

      // Legacy guard for accounts that were globally marked before teacher
      // deactivation became school-scoped.
      final userRow = await _supabase
          .from('users')
          .select('role')
          .eq('id', userId)
          .maybeSingle()
          .timeout(NetworkResilience.defaultQueryTimeout);

      if (TeacherRoles.isSoftDeleted(userRow?['role']?.toString())) {
        throw const JournalWriteBlockedException();
      }

      final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(schoolId);
      if (cleanSchoolId == null || cleanSchoolId.isEmpty) return;

      final rows = await _supabase
          .from('user_schools')
          .select('role, status')
          .eq('user_id', userId)
          .eq('school_id', cleanSchoolId)
          .inFilter('role', ['guru', 'teacher', TeacherRoles.softDeleted])
          .timeout(NetworkResilience.defaultQueryTimeout);

      var hasActiveTeacher = false;
      var hasDeactivatedTeacher = false;
      for (final row in (rows as List)) {
        final map = Map<String, dynamic>.from(row as Map);
        final role = map['role']?.toString();
        final status = map['status']?.toString();
        if (TeacherRoles.isActiveDeactivation(role: role, status: status)) {
          hasDeactivatedTeacher = true;
        } else if (TeacherRoles.isTeacher(role)) {
          final normalizedStatus = (status ?? 'active').toLowerCase();
          if (normalizedStatus == 'active' ||
              normalizedStatus == 'requested_exit') {
            hasActiveTeacher = true;
          }
        }
      }

      if (hasDeactivatedTeacher && !hasActiveTeacher) {
        throw const JournalWriteBlockedException();
      }
    } on JournalWriteBlockedException {
      rethrow;
    } catch (_) {
      // Let the actual write surface network/permission errors.
    }
  }

  @override
  Future<List<JournalModel>> getAll([
    String? schoolId,
    String? periodId,
  ]) async {
    final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(schoolId);
    final cacheKey =
        'journals_${cleanSchoolId ?? "all"}${periodId != null && periodId.isNotEmpty ? "_$periodId" : ""}';

    Future<List<JournalModel>> loadFromCache() async {
      try {
        final cached = await CacheService().loadList(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          debugPrint(
            '[RUNTIME_DEBUG:JOURNAL_REPO] Loaded ${cached.length} journals from cache.',
          );
          return cached.map((item) => JournalModel.fromJson(item)).toList();
        }
      } catch (_) {}
      return <JournalModel>[];
    }

    try {
      return await NetworkResilience.execute<List<JournalModel>>(
        operationName: 'JournalRepository.getAll',
        fallback: loadFromCache,
        networkTask: () async {
          var query = _supabase
              .from(SupabaseConstants.tableJournals)
              .select()
              .eq('is_soft_deleted', false);
          if (cleanSchoolId != null && cleanSchoolId.isNotEmpty) {
            query = query.eq('school_id', cleanSchoolId);
          }
          if (periodId != null && periodId.isNotEmpty) {
            query = query.eq('period_id', periodId);
          }
          final response = await query.order(
            SupabaseConstants.fieldDate,
            ascending: false,
          );

          final List<JournalModel> journals = [];
          final List<Map<String, dynamic>> cacheable = [];
          for (final item in (response as List)) {
            try {
              final map = item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map);
              journals.add(JournalModel.fromJson(map));
              cacheable.add(map);
            } catch (_) {}
          }

          CacheService().save(cacheKey, cacheable);
          return journals;
        },
      );
    } catch (e) {
      debugPrint(
        '[RUNTIME_DEBUG:JOURNAL_REPO] Weak signal fallback for getAll journals: $e',
      );
      return await loadFromCache();
    }
  }

  @override
  Future<List<JournalModel>> getJournalsForTeacher(String teacherId) async {
    final cacheKey = 'teacher_journals_$teacherId';

    Future<List<JournalModel>> loadFromCache() async {
      try {
        final cached = await CacheService().loadList(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          return cached.map((item) => JournalModel.fromJson(item)).toList();
        }
      } catch (_) {}
      return <JournalModel>[];
    }

    try {
      return await NetworkResilience.execute<List<JournalModel>>(
        operationName: 'JournalRepository.getJournalsForTeacher',
        fallback: loadFromCache,
        networkTask: () async {
          final response = await _supabase
              .from(SupabaseConstants.tableJournals)
              .select()
              .eq(SupabaseConstants.fieldTeacherId, teacherId)
              .eq('is_soft_deleted', false)
              .order(SupabaseConstants.fieldDate, ascending: false);

          final List<JournalModel> journals = [];
          final List<Map<String, dynamic>> cacheable = [];
          for (final item in (response as List)) {
            try {
              final map = item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map);
              journals.add(JournalModel.fromJson(map));
              cacheable.add(map);
            } catch (_) {}
          }

          CacheService().save(cacheKey, cacheable);
          return journals;
        },
      );
    } catch (e) {
      debugPrint(
        '[RUNTIME_DEBUG:JOURNAL_REPO] Weak signal fallback for teacher journals: $e',
      );
      return await loadFromCache();
    }
  }

  @override
  Future<JournalModel?> getJournalForSchedule(
    String scheduleId, {
    DateTime? date,
  }) async {
    try {
      var query = _supabase
          .from(SupabaseConstants.tableJournals)
          .select()
          .eq(SupabaseConstants.fieldScheduleId, scheduleId);

      if (date != null) {
        final startOfDay = DateTime(
          date.year,
          date.month,
          date.day,
        ).toIso8601String();
        final endOfDay = DateTime(
          date.year,
          date.month,
          date.day,
          23,
          59,
          59,
        ).toIso8601String();
        query = query.gte('date', startOfDay).lte('date', endOfDay);
      }

      final response = await query
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (response == null) return null;
      return JournalModel.fromJson(response);
    } catch (e) {
      throw Exception('Gagal memuat jurnal untuk jadwal: $e');
    }
  }

  @override
  Future<void> create(JournalModel model) async {
    try {
      final payload = model.toJson();
      // Remove attachment and local-only fields
      payload.remove('attachment');
      payload.remove('is_sync_pending');
      // Generate a UUID client-side if id is empty or not a valid UUID
      final currentId = payload['id']?.toString();
      if (!AppHelper.isValidUuid(currentId)) {
        payload['id'] = _uuid.v4();
      }

      // Auto-resolve school_id if missing
      final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(
        payload['school_id'],
      );
      if (cleanSchoolId == null || cleanSchoolId.isEmpty) {
        if (model.scheduleId.isNotEmpty) {
          try {
            final sched = await _supabase
                .from(SupabaseConstants.tableSchedules)
                .select('school_id')
                .eq('id', model.scheduleId)
                .maybeSingle();
            if (sched != null && sched['school_id'] != null) {
              payload['school_id'] = AppHelper.parseSingleCleanSchoolId(
                sched['school_id'],
              );
            }
          } catch (_) {}
        }
        final cleanAfterSched = AppHelper.parseSingleCleanSchoolId(
          payload['school_id'],
        );
        if (cleanAfterSched == null || cleanAfterSched.isEmpty) {
          final currentUid = _supabase.auth.currentUser?.id ?? model.teacherId;
          if (currentUid.isNotEmpty) {
            try {
              final userRes = await _supabase
                  .from('users')
                  .select('school_id')
                  .eq('id', currentUid)
                  .maybeSingle();
              if (userRes != null && userRes['school_id'] != null) {
                payload['school_id'] = AppHelper.parseSingleCleanSchoolId(
                  userRes['school_id'],
                );
              }
            } catch (_) {}
          }
        } else {
          payload['school_id'] = cleanAfterSched;
        }
      } else {
        payload['school_id'] = cleanSchoolId;
      }

      await _guardJournalWrite(schoolId: payload['school_id']?.toString());

      await _supabase.from(SupabaseConstants.tableJournals).insert(payload);

      // Trigger push notification to admin users via Edge Function
      try {
        await _supabase.functions.invoke(
          'send-fcm-notification',
          body: {'table': 'journals', 'type': 'INSERT', 'record': payload},
        );
      } catch (fcmErr) {
        debugPrint('FCM Notification to admin log: $fcmErr');
      }
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      throw Exception('Gagal membuat jurnal: $e');
    }
  }

  @override
  Future<void> update(JournalModel model) async {
    try {
      final payload = model.toJson();
      // Remove attachment and local-only fields
      payload.remove('attachment');
      payload.remove('is_sync_pending');

      // Preserve or resolve school_id if missing
      final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(
        payload['school_id'],
      );
      if (cleanSchoolId == null || cleanSchoolId.isEmpty) {
        if (model.scheduleId.isNotEmpty) {
          try {
            final sched = await _supabase
                .from(SupabaseConstants.tableSchedules)
                .select('school_id')
                .eq('id', model.scheduleId)
                .maybeSingle();
            if (sched != null && sched['school_id'] != null) {
              payload['school_id'] = AppHelper.parseSingleCleanSchoolId(
                sched['school_id'],
              );
            }
          } catch (_) {}
        }
      } else {
        payload['school_id'] = cleanSchoolId;
      }

      await _guardJournalWrite(schoolId: payload['school_id']?.toString());

      // `.select()` wajib dipakai: PostgREST mengembalikan 204 tanpa error
      // ketika filter tidak menemukan baris, sehingga jurnal yang belum pernah
      // masuk server akan hilang diam-diam (lihat SyncQueueService).
      final updated = await _supabase
          .from(SupabaseConstants.tableJournals)
          .update(payload)
          .eq(SupabaseConstants.fieldId, model.id)
          .select(SupabaseConstants.fieldId);
      if (updated.isEmpty) {
        throw JournalNotFoundException(model.id);
      }
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      if (e is JournalNotFoundException) rethrow;
      throw Exception('Gagal memperbarui jurnal: $e');
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      await _guardJournalWrite();
      // Get journal first to check if it has attachment
      final journal = await _supabase
          .from(SupabaseConstants.tableJournals)
          .select()
          .eq(SupabaseConstants.fieldId, id)
          .single();

      final attachmentUrl = journal[SupabaseConstants.fieldAttachmentUrl];

      // Delete file from storage if exists
      if (attachmentUrl != null && attachmentUrl.isNotEmpty) {
        try {
          // Extract file path from URL
          final filePath = _extractFilePathFromUrl(attachmentUrl);
          if (filePath.isNotEmpty) {
            await _supabase.storage
                .from(SupabaseConstants.bucketJournalAttachments)
                .remove([filePath]);
          }
        } catch (e) {
          debugPrint('Error deleting attachment file: $e');
        }
      }

      // Delete journal record
      await _supabase
          .from(SupabaseConstants.tableJournals)
          .delete()
          .eq(SupabaseConstants.fieldId, id);
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      throw Exception('Gagal menghapus jurnal: $e');
    }
  }

  @override
  Future<void> deleteMultiple(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _guardJournalWrite();
      // 1. Get attachments to delete if any (batch query)
      try {
        final List<dynamic> journals = await _supabase
            .from(SupabaseConstants.tableJournals)
            .select(SupabaseConstants.fieldAttachmentUrl)
            .inFilter(SupabaseConstants.fieldId, ids);

        final filePaths = <String>[];
        for (final row in journals) {
          final url = row[SupabaseConstants.fieldAttachmentUrl] as String?;
          if (url != null && url.isNotEmpty) {
            final path = _extractFilePathFromUrl(url);
            if (path.isNotEmpty) {
              filePaths.add(path);
            }
          }
        }
        if (filePaths.isNotEmpty) {
          await _supabase.storage
              .from(SupabaseConstants.bucketJournalAttachments)
              .remove(filePaths);
        }
      } catch (e) {
        debugPrint('Error batch deleting attachments: $e');
      }

      // 2. Single batch delete query
      await _supabase
          .from(SupabaseConstants.tableJournals)
          .delete()
          .inFilter(SupabaseConstants.fieldId, ids);
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      throw Exception('Gagal menghapus beberapa jurnal: $e');
    }
  }

  @override
  Future<void> verifyJournal(
    String journalId,
    String status, {
    String? rejectionNote,
  }) async {
    try {
      await _guardJournalWrite();
      final Map<String, dynamic> payload = {
        SupabaseConstants.fieldStatus: status,
      };
      if (status == 'rejected' && rejectionNote != null) {
        payload['rejection_note'] = rejectionNote;
      } else if (status == 'approved' || status == 'verified') {
        payload['rejection_note'] = null;
      }
      await _supabase
          .from(SupabaseConstants.tableJournals)
          .update(payload)
          .eq(SupabaseConstants.fieldId, journalId);

      // Trigger FCM Push Notification to teacher
      try {
        final journalRes = await _supabase
            .from(SupabaseConstants.tableJournals)
            .select('id, date, teacher_id')
            .eq('id', journalId)
            .maybeSingle();

        if (journalRes != null) {
          final teacherId = journalRes['teacher_id'] as String?;
          final journalDate = journalRes['date'] as String? ?? '';
          final isApproved = status == 'approved' || status == 'verified';

          if (teacherId != null && teacherId.isNotEmpty) {
            final title = isApproved
                ? 'Jurnal Disetujui'
                : 'Jurnal Ditolak';
            final body = isApproved
                ? 'Jurnal Anda tanggal $journalDate telah diverifikasi dan disetujui.'
                : 'Jurnal Anda tanggal $journalDate ditolak.${rejectionNote != null && rejectionNote.isNotEmpty ? " Catatan: $rejectionNote" : ""}';

            await _supabase.functions.invoke(
              'send-fcm-notification',
              body: {
                'user_id': teacherId,
                'title': title,
                'body': body,
                'data': {
                  'route': '/guru/journal/$journalId',
                  'journalId': journalId,
                },
              },
            );
          }
        }
      } catch (fcmErr) {
        debugPrint('FCM status update notification log: $fcmErr');
      }
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      throw Exception('Gagal memperbarui status jurnal: $e');
    }
  }

  Future<void> verifyMultiple(
    List<String> journalIds,
    String status, {
    String? rejectionNote,
  }) async {
    if (journalIds.isEmpty) return;
    try {
      await _guardJournalWrite();
      final Map<String, dynamic> payload = {
        SupabaseConstants.fieldStatus: status,
      };
      if (status == 'rejected' && rejectionNote != null) {
        payload['rejection_note'] = rejectionNote;
      } else if (status == 'approved' || status == 'verified') {
        payload['rejection_note'] = null;
      }
      await _supabase
          .from(SupabaseConstants.tableJournals)
          .update(payload)
          .inFilter(SupabaseConstants.fieldId, journalIds);
    } catch (e) {
      if (e is JournalWriteBlockedException) rethrow;
      throw Exception('Gagal memverifikasi beberapa jurnal: $e');
    }
  }

  /// Upload attachment file (as bytes) and return public URL
  Future<String> uploadAttachment(
    List<int> fileBytes,
    String fileName,
    String journalId, {
    String suffix = '',
  }) async {
    try {
      // Compress image to WebP before uploading
      final compressed = await ImageCompressor.compressToWebp(
        bytes: fileBytes,
        originalFileName: fileName,
      );

      final ts = DateTime.now().millisecondsSinceEpoch;
      final safeFileName = '$ts${suffix}_${compressed.fileName}';
      final filePath = '$journalId/$safeFileName';

      await _supabase.storage
          .from(SupabaseConstants.bucketJournalAttachments)
          .uploadBinary(
            filePath,
            compressed.bytes,
            fileOptions: const FileOptions(cacheControl: '3600', upsert: true),
          );

      // Get public URL
      final publicUrl = _supabase.storage
          .from(SupabaseConstants.bucketJournalAttachments)
          .getPublicUrl(filePath);

      return publicUrl;
    } catch (e) {
      throw Exception('Gagal mengunggah lampiran: $e');
    }
  }

  /// Update journal attachment URL
  Future<void> updateAttachmentUrl(
    String journalId,
    String attachmentUrl,
  ) async {
    try {
      await _supabase
          .from(SupabaseConstants.tableJournals)
          .update({SupabaseConstants.fieldAttachmentUrl: attachmentUrl})
          .eq(SupabaseConstants.fieldId, journalId);
    } catch (e) {
      throw Exception('Gagal memperbarui URL lampiran: $e');
    }
  }

  /// Delete attachment file from storage
  Future<void> deleteAttachment(String attachmentUrl) async {
    try {
      final filePath = _extractFilePathFromUrl(attachmentUrl);
      if (filePath.isNotEmpty) {
        await _supabase.storage
            .from(SupabaseConstants.bucketJournalAttachments)
            .remove([filePath]);
      }
    } catch (e) {
      throw Exception('Gagal menghapus file lampiran: $e');
    }
  }

  /// Extract file path from public URL
  String _extractFilePathFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final segments = uri.pathSegments;

      // URL format: .../storage/v1/object/public/journal-attachments/path/to/file
      if (segments.contains('public') &&
          segments.contains(SupabaseConstants.bucketJournalAttachments)) {
        final bucketIndex = segments.indexOf(
          SupabaseConstants.bucketJournalAttachments,
        );
        if (bucketIndex < segments.length - 1) {
          return segments.sublist(bucketIndex + 1).join('/');
        }
      }
      return '';
    } catch (e) {
      debugPrint('Error extracting file path: $e');
      return '';
    }
  }
}

class JournalWriteBlockedException implements Exception {
  const JournalWriteBlockedException();

  @override
  String toString() =>
      'Guru ini dinonaktifkan pada sekolah ini. Data tetap dapat dilihat, '
      'tetapi jurnal tidak dapat diisi, diubah, atau dihapus di sekolah ini.';
}
