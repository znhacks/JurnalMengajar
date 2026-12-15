import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'package:uuid/uuid.dart';
import '../models/journal_model.dart';
import '../repositories/journal_repository.dart';
import '../repositories/supabase_journal_repository.dart';
import '../core/services/cache_service.dart';
import '../core/services/connectivity_service.dart';
import '../core/services/sync_queue_service.dart';
import '../core/utils/helper.dart';

class JournalProvider with ChangeNotifier {
  static const _uuid = Uuid();
  final JournalRepository journalRepository;

  List<JournalModel> _journals = [];
  List<JournalModel> _teacherJournals = [];
  String? _currentSchoolId;
  bool _isLoading = false;
  String? _errorMessage;
  String? _lastTeacherId;
  bool _wasOffline = false;

  JournalProvider({required this.journalRepository}) {
    SyncQueueService.instance.registerRepository(journalRepository);
    SyncQueueService.instance.addListener(_handleSyncQueueUpdate);
    ConnectivityService.instance.addListener(_handleConnectivityChange);
    _wasOffline = ConnectivityService.instance.isOffline;
  }

  void _handleConnectivityChange() {
    final isOffline = ConnectivityService.instance.isOffline;
    if (_wasOffline && !isOffline) {
      if (_lastTeacherId != null && _lastTeacherId!.isNotEmpty) {
        loadTeacherJournals(_lastTeacherId!);
      }
      if (_currentSchoolId != null && _currentSchoolId!.isNotEmpty) {
        loadAllJournals(_currentSchoolId);
      }
    }
    _wasOffline = isOffline;
  }

  void _handleSyncQueueUpdate() {
    final syncQueue = SyncQueueService.instance;
    bool changed = false;
    for (int i = 0; i < _teacherJournals.length; i++) {
      if (_teacherJournals[i].isSyncPending && !syncQueue.isSchedulePendingSync(_teacherJournals[i].scheduleId)) {
        _teacherJournals[i] = _teacherJournals[i].copyWith(isSyncPending: false);
        changed = true;
      }
    }
    for (int i = 0; i < _journals.length; i++) {
      if (_journals[i].isSyncPending && !syncQueue.isSchedulePendingSync(_journals[i].scheduleId)) {
        _journals[i] = _journals[i].copyWith(isSyncPending: false);
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
    if (!syncQueue.isSyncing && !syncQueue.hasPendingItems) {
      if (_lastTeacherId != null && _lastTeacherId!.isNotEmpty) {
        loadTeacherJournals(_lastTeacherId!);
      } else if (_currentSchoolId != null) {
        loadAllJournals(_currentSchoolId);
      }
    }
  }

  @override
  void dispose() {
    SyncQueueService.instance.removeListener(_handleSyncQueueUpdate);
    ConnectivityService.instance.removeListener(_handleConnectivityChange);
    super.dispose();
  }

  int _loadSequence = 0;
  Future<void>? _inFlightLoadAll;
  String? _inFlightSchoolId;
  Future<void>? _inFlightTeacherLoad;
  String? _inFlightTeacherId;

  List<JournalModel> get journals => _journals;
  List<JournalModel> get teacherJournals => _teacherJournals;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  String? _selectedPeriodId;
  String? get selectedPeriodId => _selectedPeriodId;

  void setSelectedPeriodId(String? periodId) {
    _selectedPeriodId = periodId;
  }

  Future<void> loadAllJournals([String? schoolId, String? periodId]) async {
    final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(schoolId) ?? schoolId?.trim();
    final targetPeriodId = periodId ?? _selectedPeriodId;
    _selectedPeriodId = targetPeriodId;

    final inFlightKey = '${cleanSchoolId ?? "all"}_${targetPeriodId ?? "all"}';
    if (_inFlightLoadAll != null && _inFlightSchoolId == inFlightKey) {
      return _inFlightLoadAll!;
    }

    final future = _executeLoadAllJournals(cleanSchoolId, targetPeriodId);
    _inFlightLoadAll = future;
    _inFlightSchoolId = inFlightKey;
    try {
      await future;
    } finally {
      if (_inFlightLoadAll == future) {
        _inFlightLoadAll = null;
        _inFlightSchoolId = null;
      }
    }
  }

  Future<void> _executeLoadAllJournals(String? cleanSchoolId, String? targetPeriodId) async {
    final isSchoolChanged = cleanSchoolId != null && cleanSchoolId.isNotEmpty && cleanSchoolId != _currentSchoolId;

    if (isSchoolChanged) {
      _journals = [];
      _teacherJournals = [];
      _errorMessage = null;
      debugPrint('[RUNTIME_DEBUG:JOURNAL_PROVIDER] Switched school context from "$_currentSchoolId" to "$cleanSchoolId". In-memory journals purged.');
    }

    _currentSchoolId = cleanSchoolId ?? _currentSchoolId;
    _errorMessage = null;
    final int sequence = ++_loadSequence;

    final sKey = '${_currentSchoolId ?? "default"}${targetPeriodId != null && targetPeriodId.isNotEmpty ? "_$targetPeriodId" : ""}';
    final bool hasExistingJournals = _journals.isNotEmpty;
    if (!hasExistingJournals) {
      try {
        final cached = await CacheService().loadList('journals_$sKey');
        if (cached != null && cached.isNotEmpty && _journals.isEmpty && sequence == _loadSequence) {
          _journals = cached.map((j) => JournalModel.fromJson(j)).toList();
          _isLoading = false;
          notifyListeners();
        } else {
          _isLoading = true;
          notifyListeners();
        }
      } catch (_) {
        _isLoading = true;
        notifyListeners();
      }
    }

    if (ConnectivityService.instance.isOffline) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    try {
      final repo = journalRepository;
      final fresh = (repo is SupabaseJournalRepository)
          ? await repo.getAll(_currentSchoolId, targetPeriodId)
          : await repo.getAll(_currentSchoolId);
      if (sequence != _loadSequence || _currentSchoolId != cleanSchoolId) {
        debugPrint('[RUNTIME_DEBUG:JOURNAL_PROVIDER] Stale loadAllJournals dropped for $cleanSchoolId');
        return;
      }

      // Multi-tenant defense: ensure no journal from another school slips in
      List<JournalModel> scoped = fresh;
      if (_currentSchoolId != null && _currentSchoolId!.isNotEmpty) {
        scoped = scoped.where((j) {
          final sSchoolId = AppHelper.parseSingleCleanSchoolId(j.schoolId);
          return sSchoolId == _currentSchoolId;
        }).toList();
      }

      // Period defense: ensure no journal from another period slips in if targetPeriodId is set
      if (targetPeriodId != null && targetPeriodId.isNotEmpty) {
        scoped = scoped.where((j) => j.periodId == targetPeriodId).toList();
      }

      _journals = scoped;
    } catch (e) {
      if (sequence == _loadSequence) {
        _errorMessage = e.toString();
      }
    } finally {
      if (sequence == _loadSequence) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void setSchoolId(String? schoolId) {
    final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(schoolId) ?? schoolId?.trim();
    if (cleanSchoolId != _currentSchoolId) {
      _currentSchoolId = cleanSchoolId;
      if (cleanSchoolId != null && cleanSchoolId.isNotEmpty) {
        _teacherJournals.removeWhere((j) {
          final jSchool = AppHelper.parseSingleCleanSchoolId(j.schoolId) ?? j.schoolId?.trim();
          return jSchool != null && jSchool.isNotEmpty && jSchool != cleanSchoolId;
        });
      } else {
        _teacherJournals = [];
      }
    }
  }

  Future<void> loadTeacherJournals(String teacherId) async {
    final teacherKey = '${_currentSchoolId ?? "all"}_$teacherId';
    if (_inFlightTeacherLoad != null && _inFlightTeacherId == teacherKey) {
      return _inFlightTeacherLoad!;
    }

    final future = _executeLoadTeacherJournals(teacherId);
    _inFlightTeacherLoad = future;
    _inFlightTeacherId = teacherKey;
    try {
      await future;
    } finally {
      if (_inFlightTeacherLoad == future) {
        _inFlightTeacherLoad = null;
        _inFlightTeacherId = null;
      }
    }
  }

  Future<void> _executeLoadTeacherJournals(String teacherId) async {
    final cleanSchoolId = _currentSchoolId;
    final scopedKey = 'teacher_journals_${cleanSchoolId ?? "all"}_$teacherId';
    _errorMessage = null;

    if (_lastTeacherId != teacherId) {
      _teacherJournals = [];
      _lastTeacherId = teacherId;
    }

    final bool hasExistingTeacherJournals = _teacherJournals.isNotEmpty;
    if (!hasExistingTeacherJournals) {
      try {
        final cached = await CacheService().loadList(scopedKey) ??
            await CacheService().loadList('teacher_journals_$teacherId') ??
            await CacheService().loadList('journals_teacher_$teacherId');
        if (cached != null && cached.isNotEmpty && _teacherJournals.isEmpty) {
          final mapped = cached.map((j) => JournalModel.fromJson(j)).toList();
          final filtered = (cleanSchoolId != null && cleanSchoolId.isNotEmpty)
              ? mapped.where((j) {
                  final jSchoolId = AppHelper.parseSingleCleanSchoolId(j.schoolId) ?? j.schoolId?.trim();
                  return jSchoolId == cleanSchoolId;
                }).toList()
              : mapped;
          _teacherJournals = filtered;
          _mergePendingQueueIntoTeacherJournals(teacherId, cleanSchoolId);
          _isLoading = false;
          notifyListeners();
        } else {
          _mergePendingQueueIntoTeacherJournals(teacherId, cleanSchoolId);
          _isLoading = _teacherJournals.isEmpty;
          notifyListeners();
        }
      } catch (_) {
        _mergePendingQueueIntoTeacherJournals(teacherId, cleanSchoolId);
        _isLoading = _teacherJournals.isEmpty;
        notifyListeners();
      }
    } else {
      _mergePendingQueueIntoTeacherJournals(teacherId, cleanSchoolId);
    }

    if (ConnectivityService.instance.isOffline) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    try {
      final fresh = await journalRepository.getJournalsForTeacher(teacherId);
      final filteredFresh = (cleanSchoolId != null && cleanSchoolId.isNotEmpty)
          ? fresh.where((j) {
              final jSchoolId = AppHelper.parseSingleCleanSchoolId(j.schoolId) ?? j.schoolId?.trim();
              return jSchoolId == cleanSchoolId;
            }).toList()
          : fresh;

      _teacherJournals = filteredFresh;
      _mergePendingQueueIntoTeacherJournals(teacherId, cleanSchoolId);
      try {
        CacheService().save(scopedKey, _teacherJournals.map((e) => e.toJson()).toList());
      } catch (_) {}
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void clearTeacherJournalsCache() {
    _teacherJournals = [];
    _lastTeacherId = null;
    notifyListeners();
  }

  /// Bersihkan seluruh state in-memory saat logout atau berganti akun.
  void reset() {
    _journals = [];
    _teacherJournals = [];
    _lastTeacherId = null;
    _currentSchoolId = null;
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<JournalModel?> getJournalForSchedule(String scheduleId, {DateTime? date}) async {
    for (final j in _teacherJournals) {
      if (j.scheduleId == scheduleId) {
        if (date != null) {
          if (j.date.year == date.year &&
              j.date.month == date.month &&
              j.date.day == date.day) {
            return j;
          }
        } else {
          return j;
        }
      }
    }

    if (ConnectivityService.instance.isOffline) {
      return null;
    }

    try {
      return await journalRepository.getJournalForSchedule(scheduleId, date: date);
    } catch (_) {
      return null;
    }
  }

  Future<bool> createJournal(
    JournalModel model, {
    List<Uint8List>? imageBytesList,
    List<String>? imageNamesList,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final baseModel = (_currentSchoolId != null && _currentSchoolId!.isNotEmpty && (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: _currentSchoolId)
          : model;
      final effectiveId = (baseModel.id.isNotEmpty && AppHelper.isValidUuid(baseModel.id))
          ? baseModel.id
          : _uuid.v4();
      final finalModel = baseModel.copyWith(id: effectiveId);

      // Jika offline, simpan langsung ke antrean Outbox
      if (ConnectivityService.instance.isOffline) {
        final pendingModel = finalModel.copyWith(isSyncPending: true);
        await SyncQueueService.instance.enqueueJournal(
          journal: pendingModel,
          isUpdate: false,
          imageBytesList: imageBytesList,
          imageNamesList: imageNamesList,
        );
        _addOptimisticJournal(pendingModel);
        return true;
      }

      await journalRepository.create(finalModel);

      // Upload foto lampiran jika ada (max 3, web-compatible)
      if (imageBytesList != null && imageBytesList.isNotEmpty &&
          imageNamesList != null && imageNamesList.isNotEmpty &&
          journalRepository is SupabaseJournalRepository) {
        final supabaseRepo = journalRepository as SupabaseJournalRepository;
        final bytesList = imageBytesList;
        final namesList = imageNamesList;
        final createdJournal = await journalRepository.getJournalForSchedule(
          finalModel.scheduleId,
          date: finalModel.date,
        );
        if (createdJournal != null) {
          try {
            final uploadedUrls = <String>[];
            for (int i = 0; i < bytesList.length && i < 3; i++) {
              final url = await supabaseRepo.uploadAttachment(
                bytesList[i],
                namesList[i],
                createdJournal.id,
                suffix: '_${i + 1}',
              );
              uploadedUrls.add(url);
            }
            await supabaseRepo.updateAttachmentUrl(createdJournal.id, uploadedUrls.join(','));
          } catch (storageError) {
            debugPrint('Gagal mengunggah lampiran: $storageError');
            await loadAllJournals(_currentSchoolId);
            if (finalModel.teacherId.isNotEmpty) {
              await loadTeacherJournals(finalModel.teacherId);
            }
            _errorMessage = 'Jurnal berhasil disimpan, namun lampiran gagal diunggah: ${storageError.toString().replaceAll('Exception: ', '')}';
            notifyListeners();
            return true;
          }
        }
      }

      await loadAllJournals(_currentSchoolId);
      if (model.teacherId.isNotEmpty) {
        await loadTeacherJournals(model.teacherId);
      }
      return true;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isNetworkIssue = errStr.contains('socketexception') ||
          errStr.contains('clientexception') ||
          errStr.contains('timeout') ||
          errStr.contains('network') ||
          errStr.contains('failed host lookup') ||
          errStr.contains('handshake');

      if (isNetworkIssue) {
        ConnectivityService.instance.reportOffline();
        final baseModel = (_currentSchoolId != null && _currentSchoolId!.isNotEmpty && (model.schoolId == null || model.schoolId!.isEmpty))
            ? model.copyWith(schoolId: _currentSchoolId)
            : model;
        final pendingId = (baseModel.id.isNotEmpty && AppHelper.isValidUuid(baseModel.id))
            ? baseModel.id
            : _uuid.v4();
        final pendingModel = baseModel.copyWith(
          id: pendingId,
          isSyncPending: true,
        );
        await SyncQueueService.instance.enqueueJournal(
          journal: pendingModel,
          isUpdate: false,
          imageBytesList: imageBytesList,
          imageNamesList: imageNamesList,
        );
        _addOptimisticJournal(pendingModel);
        return true;
      }

      String msg = e.toString().replaceAll('Exception: ', '');
      if (msg.contains('journals_schedule_id_fkey') || msg.contains('23503')) {
        msg = 'Jadwal ini tidak ditemukan di database (ID jadwal tidak terdaftar atau sudah dihapus). Silakan refresh halaman jadwal Anda.';
      }
      _errorMessage = msg;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateJournal(
    JournalModel model, {
    List<Uint8List>? imageBytesList,
    List<String>? imageNamesList,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final finalModel = (_currentSchoolId != null && _currentSchoolId!.isNotEmpty && (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: _currentSchoolId)
          : model;

      if (ConnectivityService.instance.isOffline) {
        final pendingModel = finalModel.copyWith(isSyncPending: true);
        await SyncQueueService.instance.enqueueJournal(
          journal: pendingModel,
          isUpdate: true,
          imageBytesList: imageBytesList,
          imageNamesList: imageNamesList,
        );
        _addOptimisticJournal(pendingModel);
        return true;
      }

      await journalRepository.update(finalModel);

      // Upload foto lampiran baru jika ada (max 3)
      if (imageBytesList != null && imageBytesList.isNotEmpty &&
          imageNamesList != null && imageNamesList.isNotEmpty &&
          journalRepository is SupabaseJournalRepository) {
        final supabaseRepo = journalRepository as SupabaseJournalRepository;
        final bytesList = imageBytesList;
        final namesList = imageNamesList;
        try {
          final uploadedUrls = <String>[];
          for (int i = 0; i < bytesList.length && i < 3; i++) {
            final url = await supabaseRepo.uploadAttachment(
              bytesList[i],
              namesList[i],
              model.id,
              suffix: '_${i + 1}',
            );
            uploadedUrls.add(url);
          }
          await supabaseRepo.updateAttachmentUrl(model.id, uploadedUrls.join(','));
        } catch (storageError) {
          debugPrint('Gagal mengunggah lampiran saat update: $storageError');
          await loadAllJournals(_currentSchoolId);
          if (model.teacherId.isNotEmpty) await loadTeacherJournals(model.teacherId);
          _errorMessage = 'Jurnal berhasil diperbarui, namun lampiran gagal diunggah: ${storageError.toString().replaceAll('Exception: ', '')}';
          notifyListeners();
          return true;
        }
      }

      final jIdx = _journals.indexWhere((j) => j.id == finalModel.id);
      if (jIdx != -1) {
        _journals[jIdx] = finalModel;
      }
      final tIdx = _teacherJournals.indexWhere((j) => j.id == finalModel.id);
      if (tIdx != -1) {
        _teacherJournals[tIdx] = finalModel;
      }

      // Sync in background without blocking
      final sId = _currentSchoolId;
      if (sId != null && sId.isNotEmpty) {
        loadAllJournals(sId);
      }
      if (model.teacherId.isNotEmpty) {
        loadTeacherJournals(model.teacherId);
      }
      return true;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isNetworkIssue = errStr.contains('socketexception') ||
          errStr.contains('clientexception') ||
          errStr.contains('timeout') ||
          errStr.contains('network') ||
          errStr.contains('failed host lookup') ||
          errStr.contains('handshake');

      if (isNetworkIssue) {
        ConnectivityService.instance.reportOffline();
        final pendingModel = model.copyWith(
          schoolId: _currentSchoolId ?? model.schoolId,
          isSyncPending: true,
        );
        await SyncQueueService.instance.enqueueJournal(
          journal: pendingModel,
          isUpdate: true,
          imageBytesList: imageBytesList,
          imageNamesList: imageNamesList,
        );
        _addOptimisticJournal(pendingModel);
        return true;
      }

      String msg = e.toString().replaceAll('Exception: ', '');
      if (msg.contains('journals_schedule_id_fkey') || msg.contains('23503')) {
        msg = 'Jadwal ini tidak ditemukan di database (ID jadwal tidak terdaftar atau sudah dihapus). Silakan refresh halaman jadwal Anda.';
      }
      _errorMessage = msg;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _mergePendingQueueIntoTeacherJournals(
    String teacherId,
    String? cleanSchoolId,
  ) {
    final queueItems = SyncQueueService.instance.queue;
    if (queueItems.isEmpty) return;

    for (final item in queueItems) {
      try {
        final queued = JournalModel.fromJson(item.journalData).copyWith(
          isSyncPending: true,
        );
        if (queued.teacherId.isNotEmpty && queued.teacherId != teacherId) {
          continue;
        }
        if (cleanSchoolId != null && cleanSchoolId.isNotEmpty) {
          final qSchoolId =
              AppHelper.parseSingleCleanSchoolId(queued.schoolId) ??
              queued.schoolId?.trim();
          if (qSchoolId != null &&
              qSchoolId.isNotEmpty &&
              qSchoolId != cleanSchoolId) {
            continue;
          }
        }
        final existingIdx = _teacherJournals.indexWhere(
          (j) =>
              (queued.scheduleId.isNotEmpty &&
                  j.scheduleId == queued.scheduleId) ||
              j.id == queued.id,
        );
        if (existingIdx != -1) {
          _teacherJournals[existingIdx] = queued;
        } else {
          _teacherJournals.insert(0, queued);
        }
      } catch (_) {}
    }
  }

  /// Exposes optimistic journal insertion for offline modal editing
  void addOptimisticJournal(JournalModel journal) => _addOptimisticJournal(journal);

  void _addOptimisticJournal(JournalModel journal) {
    final tIdx = _teacherJournals.indexWhere((j) => j.scheduleId == journal.scheduleId);
    if (tIdx != -1) {
      _teacherJournals[tIdx] = journal;
    } else {
      _teacherJournals.insert(0, journal);
    }
    final jIdx = _journals.indexWhere((j) => j.scheduleId == journal.scheduleId);
    if (jIdx != -1) {
      _journals[jIdx] = journal;
    } else {
      _journals.insert(0, journal);
    }
    if (journal.teacherId.isNotEmpty) {
      final serialized = _teacherJournals.map((e) => e.toJson()).toList();
      final scopedKey =
          'teacher_journals_${_currentSchoolId ?? "all"}_${journal.teacherId}';
      CacheService().save(scopedKey, serialized);
      CacheService().save(
        'journals_teacher_${journal.teacherId}',
        serialized,
      );
    }
    notifyListeners();
  }

  Future<bool> deleteJournal(String id, String teacherId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await journalRepository.delete(id);
      _journals.removeWhere((j) => j.id == id);
      _teacherJournals.removeWhere((j) => j.id == id);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> verifyJournal(String journalId, String status, {String? rejectionNote, String? teacherId}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      JournalModel? targetJournal;
      try {
        targetJournal = _journals.firstWhere(
          (j) => j.id == journalId,
          orElse: () => _teacherJournals.firstWhere((j) => j.id == journalId),
        );
      } catch (_) {}

      if (targetJournal == null && teacherId != null && teacherId.isNotEmpty) {
        try {
          final tJournals = await journalRepository.getJournalsForTeacher(teacherId);
          targetJournal = tJournals.firstWhere((j) => j.id == journalId);
        } catch (_) {}
      }

      await journalRepository.verifyJournal(journalId, status, rejectionNote: rejectionNote);

      // Optimistic update: instantly update status in memory so pending list removes it in 0ms
      final jIdx = _journals.indexWhere((j) => j.id == journalId);
      if (jIdx != -1) {
        _journals[jIdx] = _journals[jIdx].copyWith(status: status, rejectionNote: rejectionNote);
      }
      final tIdx = _teacherJournals.indexWhere((j) => j.id == journalId);
      if (tIdx != -1) {
        _teacherJournals[tIdx] = _teacherJournals[tIdx].copyWith(status: status, rejectionNote: rejectionNote);
      }

      // If an absence journal (sakit/izin) is rejected, automatically reject all other absence journals
      // for this teacher on the same date (e.g. multi-schedule absence today)
      if (status == 'rejected' && targetJournal != null && targetJournal.isTeacherAbsence) {
        final targetDate = targetJournal.date;
        final teacherIdToUse = targetJournal.teacherId;

        final candidateMap = <String, JournalModel>{};
        for (final j in _journals) {
          candidateMap[j.id] = j;
        }
        for (final j in _teacherJournals) {
          candidateMap[j.id] = j;
        }
        if (teacherIdToUse.isNotEmpty) {
          try {
            final tJournals = await journalRepository.getJournalsForTeacher(teacherIdToUse);
            for (final j in tJournals) {
              candidateMap[j.id] = j;
            }
          } catch (_) {}
        }

        final otherAbsences = candidateMap.values.where((j) {
          return j.id != targetJournal!.id &&
              j.teacherId == teacherIdToUse &&
              j.date.year == targetDate.year &&
              j.date.month == targetDate.month &&
              j.date.day == targetDate.day &&
              j.isTeacherAbsence &&
              j.status != 'rejected';
        }).toList();

        for (final other in otherAbsences) {
          await journalRepository.verifyJournal(
            other.id,
            'rejected',
            rejectionNote: rejectionNote ?? targetJournal.rejectionNote,
          );
          final oIdx = _journals.indexWhere((j) => j.id == other.id);
          if (oIdx != -1) {
            _journals[oIdx] = _journals[oIdx].copyWith(status: 'rejected', rejectionNote: rejectionNote ?? targetJournal.rejectionNote);
          }
          final otIdx = _teacherJournals.indexWhere((j) => j.id == other.id);
          if (otIdx != -1) {
            _teacherJournals[otIdx] = _teacherJournals[otIdx].copyWith(status: 'rejected', rejectionNote: rejectionNote ?? targetJournal.rejectionNote);
          }
        }
      }

      // Background refresh without blocking UI
      final sId = _currentSchoolId;
      if (sId != null && sId.isNotEmpty) {
        loadAllJournals(sId);
      }
      final effectiveTeacherId = (teacherId != null && teacherId.isNotEmpty)
          ? teacherId
          : targetJournal?.teacherId;
      if (effectiveTeacherId != null && effectiveTeacherId.isNotEmpty) {
        loadTeacherJournals(effectiveTeacherId);
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleJournals(List<String> ids) async {
    if (ids.isEmpty) return true;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await journalRepository.deleteMultiple(ids);
      final idSet = ids.toSet();
      _journals.removeWhere((j) => idSet.contains(j.id));
      _teacherJournals.removeWhere((j) => idSet.contains(j.id));
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> verifyMultipleJournals(
    List<String> journalIds,
    String status, {
    String? rejectionNote,
  }) async {
    if (journalIds.isEmpty) return true;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final repo = journalRepository;
      if (repo is SupabaseJournalRepository) {
        await repo.verifyMultiple(
          journalIds,
          status,
          rejectionNote: rejectionNote,
        );
      } else {
        for (final id in journalIds) {
          await repo.verifyJournal(id, status, rejectionNote: rejectionNote);
        }
      }

      final idSet = journalIds.toSet();
      for (int i = 0; i < _journals.length; i++) {
        if (idSet.contains(_journals[i].id)) {
          _journals[i] = _journals[i].copyWith(
            status: status,
            rejectionNote: status == 'rejected' ? rejectionNote : null,
          );
        }
      }
      for (int i = 0; i < _teacherJournals.length; i++) {
        if (idSet.contains(_teacherJournals[i].id)) {
          _teacherJournals[i] = _teacherJournals[i].copyWith(
            status: status,
            rejectionNote: status == 'rejected' ? rejectionNote : null,
          );
        }
      }

      final sId = _currentSchoolId;
      if (sId != null && sId.isNotEmpty) {
        loadAllJournals(sId);
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
