import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/user_model.dart';
import '../models/period_model.dart';
import '../models/subject_model.dart';
import '../models/hour_model.dart';
import '../models/class_model.dart';
import '../models/teacher_model.dart';
import '../models/school_model.dart';
import '../repositories/period_repository.dart';
import '../repositories/subject_repository.dart';
import '../repositories/hour_repository.dart';
import '../repositories/class_repository.dart';
import '../repositories/supabase_class_repository.dart';
import '../repositories/teacher_repository.dart';
import '../models/student_model.dart';
import '../models/student_academic_history_model.dart';
import '../repositories/student_repository.dart';
import '../repositories/supabase_student_repository.dart';
import '../repositories/school_repository.dart';
import '../core/services/cache_service.dart';
import '../core/services/connectivity_service.dart';
import '../core/utils/helper.dart';

const _uuid = Uuid();

class MasterDataProvider with ChangeNotifier {
  final PeriodRepository periodRepository;
  final SubjectRepository subjectRepository;
  final HourRepository hourRepository;
  final ClassRepository classRepository;
  final TeacherRepository teacherRepository;
  final StudentRepository studentRepository;
  final SchoolRepository? schoolRepository;

  List<PeriodModel> _periods = [];
  List<SubjectModel> _subjects = [];
  List<HourModel> _hours = [];
  List<ClassModel> _classes = [];
  List<TeacherModel> _teachers = [];
  List<StudentModel> _students = [];
  String? _currentStudentsClassId;
  List<SchoolModel> _schools = [];
  String? _currentSchoolId;

  bool _isLoading = false;
  String? _errorMessage;
  bool _wasOffline = false;

  MasterDataProvider({
    required this.periodRepository,
    required this.subjectRepository,
    required this.hourRepository,
    required this.classRepository,
    required this.teacherRepository,
    required this.studentRepository,
    this.schoolRepository,
  }) {
    ConnectivityService.instance.addListener(_handleConnectivityChange);
    _wasOffline = ConnectivityService.instance.isOffline;
  }

  void _handleConnectivityChange() {
    final isOffline = ConnectivityService.instance.isOffline;
    if (_wasOffline && !isOffline) {
      if (_currentSchoolId != null && _currentSchoolId!.isNotEmpty) {
        loadAllData(_currentSchoolId!);
      }
    }
    _wasOffline = isOffline;
  }

  @override
  void dispose() {
    ConnectivityService.instance.removeListener(_handleConnectivityChange);
    super.dispose();
  }

  // Getters
  List<PeriodModel> get periods => _periods;
  List<SubjectModel> get subjects => _subjects;
  List<HourModel> get hours => _hours;
  List<ClassModel> get classes => _classes;
  List<TeacherModel> get teachers => _teachers;
  List<StudentModel> get students => _students;
  List<SchoolModel> get schools => _schools;
  String? get currentSchoolId => _currentSchoolId;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  PeriodModel? get activePeriod {
    try {
      return _periods.firstWhere((p) => p.isActive);
    } catch (_) {
      return null;
    }
  }

  int _loadSequence = 0;
  Future<void>? _inFlightLoadAll;
  String? _inFlightSchoolId;

  Future<void> loadAllData([String? schoolId]) async {
    final cleanSchoolId =
        AppHelper.parseSingleCleanSchoolId(schoolId) ?? schoolId?.trim();

    if (_inFlightLoadAll != null && _inFlightSchoolId == cleanSchoolId) {
      return _inFlightLoadAll!;
    }

    final future = _executeLoadAllData(cleanSchoolId);
    _inFlightLoadAll = future;
    _inFlightSchoolId = cleanSchoolId;
    try {
      await future;
    } finally {
      if (_inFlightLoadAll == future) {
        _inFlightLoadAll = null;
        _inFlightSchoolId = null;
      }
    }
  }

  Future<void> _executeLoadAllData(String? cleanSchoolId) async {
    final isSchoolChanged =
        cleanSchoolId != null &&
        cleanSchoolId.isNotEmpty &&
        cleanSchoolId != _currentSchoolId;

    if (isSchoolChanged) {
      // ATOMIC TENANT PURGE: Clear previous school's in-memory data immediately
      // so no stale data from School A bleeds into School B!
      _periods = [];
      _subjects = [];
      _hours = [];
      _classes = [];
      _teachers = [];
      _errorMessage = null;
      debugPrint(
        '[RUNTIME_DEBUG:MASTER_DATA] Switched school context from "$_currentSchoolId" to "$cleanSchoolId". In-memory state purged.',
      );
    }

    _currentSchoolId = cleanSchoolId ?? _currentSchoolId;
    _errorMessage = null;
    final int sequence = ++_loadSequence;

    // SWR Instant Cache Population: If lists are empty, render from disk cache immediately (0ms)
    final sKey = _currentSchoolId ?? 'default';
    final bool hasInMemoryData =
        _classes.isNotEmpty && _subjects.isNotEmpty && _teachers.isNotEmpty;
    if (!hasInMemoryData) {
      try {
        final cachedPeriods = await CacheService().loadList('periods_$sKey');
        final cachedSubjects = await CacheService().loadList('subjects_$sKey');
        final cachedHours = await CacheService().loadList('hours_$sKey');
        final cachedClasses = await CacheService().loadList('classes_$sKey');
        final cachedTeachers = await CacheService().loadList('teachers_$sKey');

        bool hasAnyCache = false;
        if (cachedPeriods != null &&
            cachedPeriods.isNotEmpty &&
            _periods.isEmpty &&
            sequence == _loadSequence) {
          _periods = cachedPeriods.map((p) => PeriodModel.fromJson(p)).toList();
          hasAnyCache = true;
        }
        if (cachedSubjects != null &&
            cachedSubjects.isNotEmpty &&
            _subjects.isEmpty &&
            sequence == _loadSequence) {
          _subjects = cachedSubjects
              .map((s) => SubjectModel.fromJson(s))
              .toList();
          hasAnyCache = true;
        }
        if (cachedHours != null &&
            cachedHours.isNotEmpty &&
            _hours.isEmpty &&
            sequence == _loadSequence) {
          _hours = cachedHours.map((h) => HourModel.fromJson(h)).toList();
          hasAnyCache = true;
        }
        if (cachedClasses != null &&
            cachedClasses.isNotEmpty &&
            _classes.isEmpty &&
            sequence == _loadSequence) {
          _classes = cachedClasses.map((c) => ClassModel.fromJson(c)).toList();
          hasAnyCache = true;
        }
        if (cachedTeachers != null &&
            cachedTeachers.isNotEmpty &&
            _teachers.isEmpty &&
            sequence == _loadSequence) {
          _teachers = cachedTeachers
              .map((t) => TeacherModel.fromJson(t))
              .toList();
          hasAnyCache = true;
        }

        if (hasAnyCache) {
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
      final results = await Future.wait([
        periodRepository.getAll(_currentSchoolId).catchError((err) {
          debugPrint('[RUNTIME_DEBUG:MASTER_DATA] periods error: $err');
          return <PeriodModel>[];
        }),
        subjectRepository.getAll(_currentSchoolId).catchError((err) {
          debugPrint('[RUNTIME_DEBUG:MASTER_DATA] subjects error: $err');
          return <SubjectModel>[];
        }),
        hourRepository.getAll(_currentSchoolId).catchError((err) {
          debugPrint('[RUNTIME_DEBUG:MASTER_DATA] hours error: $err');
          return <HourModel>[];
        }),
        classRepository.getAll(_currentSchoolId).catchError((err) {
          debugPrint('[RUNTIME_DEBUG:MASTER_DATA] classes error: $err');
          return <ClassModel>[];
        }),
        (_currentSchoolId != null && _currentSchoolId!.isNotEmpty)
            ? teacherRepository.getAllForSchool(_currentSchoolId!).catchError((
                err,
              ) {
                debugPrint('[RUNTIME_DEBUG:MASTER_DATA] teachers error: $err');
                return <TeacherModel>[];
              })
            : Future.value(<TeacherModel>[]),
        (_currentSchoolId != null &&
                _currentSchoolId!.isNotEmpty &&
                schoolRepository != null)
            ? Future.sync(
                () => schoolRepository!.getById(_currentSchoolId!),
              ).then((s) => s != null ? [s] : <SchoolModel>[]).catchError((
                err,
              ) {
                debugPrint('[RUNTIME_DEBUG:MASTER_DATA] school error: $err');
                return <SchoolModel>[];
              })
            : Future.value(_schools),
      ]);

      if (sequence != _loadSequence || _currentSchoolId != cleanSchoolId) {
        debugPrint(
          '[RUNTIME_DEBUG:MASTER_DATA] Stale loadAllData dropped for $cleanSchoolId',
        );
        return;
      }

      final newPeriods = results[0] as List<PeriodModel>;
      final newSubjects = results[1] as List<SubjectModel>;
      final newHours = results[2] as List<HourModel>;
      final newClasses = results[3] as List<ClassModel>;
      final newTeachers = results[4] as List<TeacherModel>;
      final newSchools = results[5] as List<SchoolModel>;

      // Multi-tenant defense: ensure no master data from another school slips in
      if (_currentSchoolId != null && _currentSchoolId!.isNotEmpty) {
        _periods = newPeriods.where((p) {
          final sId = AppHelper.parseSingleCleanSchoolId(p.schoolId);
          return sId == _currentSchoolId;
        }).toList();
        _subjects = newSubjects.where((s) {
          final sId = AppHelper.parseSingleCleanSchoolId(s.schoolId);
          return sId == _currentSchoolId;
        }).toList();
        _hours = newHours.where((h) {
          final sId = AppHelper.parseSingleCleanSchoolId(h.schoolId);
          return sId == _currentSchoolId;
        }).toList();
        _classes = newClasses.where((c) {
          final sId = AppHelper.parseSingleCleanSchoolId(c.schoolId);
          return sId == _currentSchoolId;
        }).toList();
        _teachers = newTeachers;
      } else {
        _periods = newPeriods;
        _subjects = newSubjects;
        _hours = newHours;
        _classes = newClasses;
        _teachers = newTeachers;
      }
      if (newSchools.isNotEmpty) _schools = newSchools;

      debugPrint(
        '[RUNTIME_DEBUG:MASTER_DATA] Loaded isolated data for $_currentSchoolId -> Periods: ${_periods.length}, Subjects: ${_subjects.length}, Hours: ${_hours.length}, Classes: ${_classes.length}, Teachers: ${_teachers.length}',
      );
    } catch (e) {
      if (sequence == _loadSequence) {
        _errorMessage = e.toString();
        debugPrint('[RUNTIME_DEBUG:MASTER_DATA] ERROR in loadAllData: $e');
      }
    } finally {
      if (sequence == _loadSequence) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void _syncPeriodsCache() {
    final sKey = _currentSchoolId ?? 'default';
    CacheService().save('periods_$sKey', _periods.map((e) => e.toJson()).toList());
  }

  void _syncSubjectsCache() {
    final sKey = _currentSchoolId ?? 'default';
    CacheService().save('subjects_$sKey', _subjects.map((e) => e.toJson()).toList());
  }

  void _syncHoursCache() {
    final sKey = _currentSchoolId ?? 'default';
    CacheService().save('hours_$sKey', _hours.map((e) => e.toJson()).toList());
  }

  void _syncClassesCache() {
    final sKey = _currentSchoolId ?? 'default';
    CacheService().save('classes_$sKey', _classes.map((e) => e.toJson()).toList());
  }

  void _syncTeachersCache() {
    final sKey = _currentSchoolId ?? 'default';
    CacheService().save('teachers_$sKey', _teachers.map((e) => e.toJson()).toList());
  }

  // Periods.
  Future<bool> createPeriod(PeriodModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await periodRepository.create(finalModel);
      _periods.removeWhere((p) => p.id == finalModel.id);
      _periods.add(finalModel);
      _periods.sort((a, b) => b.isActive ? 1 : (a.isActive ? -1 : a.name.compareTo(b.name)));
      _syncPeriodsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updatePeriod(PeriodModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await periodRepository.update(finalModel);
      final idx = _periods.indexWhere((p) => p.id == finalModel.id);
      if (idx != -1) {
        _periods[idx] = finalModel;
      } else {
        _periods.add(finalModel);
      }
      _periods.sort((a, b) => b.isActive ? 1 : (a.isActive ? -1 : a.name.compareTo(b.name)));
      _syncPeriodsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deletePeriod(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      await periodRepository.delete(id);
      _periods.removeWhere((p) => p.id == id);
      _syncPeriodsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Subjects.
  Future<bool> createSubject(SubjectModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await subjectRepository.create(finalModel);
      _subjects.removeWhere((s) => s.id == finalModel.id);
      _subjects.add(finalModel);
      _subjects.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncSubjectsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateSubject(SubjectModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await subjectRepository.update(finalModel);
      final idx = _subjects.indexWhere((s) => s.id == finalModel.id);
      if (idx != -1) {
        _subjects[idx] = finalModel;
      } else {
        _subjects.add(finalModel);
      }
      _subjects.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncSubjectsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteSubject(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      await subjectRepository.delete(id);
      _subjects.removeWhere((s) => s.id == id);
      _syncSubjectsCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Hours.
  Future<bool> createHour(HourModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      final modelWithId = finalModel.id.isEmpty
          ? finalModel.copyWith(id: _uuid.v4())
          : finalModel;
      await hourRepository.create(modelWithId);
      _hours.removeWhere((h) => h.id == modelWithId.id);
      _hours.add(modelWithId);
      _hours.sort((a, b) => a.teachingHour.compareTo(b.teachingHour));
      _syncHoursCache();
      return true;
    } catch (e) {
      _errorMessage = _cleanHourError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateHour(HourModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await hourRepository.update(finalModel);
      final idx = _hours.indexWhere((h) => h.id == finalModel.id);
      if (idx != -1) {
        _hours[idx] = finalModel;
      } else {
        _hours.add(finalModel);
      }
      _hours.sort((a, b) => a.teachingHour.compareTo(b.teachingHour));
      _syncHoursCache();
      return true;
    } catch (e) {
      _errorMessage = _cleanHourError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  String _cleanHourError(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  Future<bool> deleteHour(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      await hourRepository.delete(id);
      _hours.removeWhere((h) => h.id == id);
      _syncHoursCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Classes.
  Future<bool> createClass(ClassModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await classRepository.create(finalModel);
      _classes.removeWhere((c) => c.id == finalModel.id);
      _classes.add(finalModel);
      _classes.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncClassesCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createMultipleClasses(List<ClassModel> models) async {
    if (models.isEmpty) return true;
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId = _currentSchoolId;
      final finalModels = models.map((model) {
        final effectiveModelSchoolId =
            (model.schoolId != null && model.schoolId!.isNotEmpty)
                ? model.schoolId
                : effectiveSchoolId;
        return (effectiveModelSchoolId != null &&
                effectiveModelSchoolId.isNotEmpty &&
                (model.schoolId == null || model.schoolId!.isEmpty))
            ? model.copyWith(schoolId: effectiveModelSchoolId)
            : model;
      }).toList();

      if (classRepository is SupabaseClassRepository) {
        await (classRepository as SupabaseClassRepository).createMultiple(finalModels);
      } else {
        for (final m in finalModels) {
          await classRepository.create(m);
        }
      }

      for (final m in finalModels) {
        _classes.removeWhere((c) => c.name.toLowerCase() == m.name.toLowerCase());
        _classes.add(m);
      }
      _classes.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncClassesCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateClass(ClassModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final effectiveSchoolId =
          (model.schoolId != null && model.schoolId!.isNotEmpty)
          ? model.schoolId
          : _currentSchoolId;
      final finalModel =
          (effectiveSchoolId != null &&
              effectiveSchoolId.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: effectiveSchoolId)
          : model;
      await classRepository.update(finalModel);
      final idx = _classes.indexWhere((c) => c.id == finalModel.id);
      if (idx != -1) {
        _classes[idx] = finalModel;
      } else {
        _classes.add(finalModel);
      }
      _classes.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncClassesCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteClass(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      await classRepository.delete(id);
      _classes.removeWhere((c) => c.id == id);
      _syncClassesCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<List<SubjectModel>> getRegistrationSubjects(String schoolId) async {
    final repo = subjectRepository;
    if (repo is RegistrationSubjectRepository) {
      return (repo as RegistrationSubjectRepository).getForRegistration(
        schoolId,
      );
    }
    return repo.getAll(schoolId);
  }

  // Schools (plan).
  Future<SchoolModel?> validateActivationCode(String code) async {
    if (schoolRepository != null) {
      return await schoolRepository!.validateActivationCode(code);
    }
    return null;
  }

  /// Cari sekolah dari kode gabung guru (boleh null jika tidak ada).
  Future<SchoolModel?> validateTeacherJoinCode(String code) async {
    if (schoolRepository != null) {
      return await schoolRepository!.validateTeacherJoinCode(code);
    }
    return null;
  }

  Future<SchoolModel> activateSchoolWithCode({
    required String currentSchoolId,
    required String activationCode,
  }) async {
    if (schoolRepository == null) {
      throw Exception('Repository sekolah belum diinisialisasi');
    }
    _isLoading = true;
    notifyListeners();
    try {
      final updatedSchool = await schoolRepository!.activateSchoolWithCode(
        currentSchoolId: currentSchoolId,
        activationCode: activationCode,
      );
      _schools = await schoolRepository!.getAll();
      return updatedSchool;
    } catch (e) {
      _errorMessage = e.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateSchoolPlan(
    String schoolId,
    String plan,
    String activationCode,
  ) async {
    _isLoading = true;
    notifyListeners();
    try {
      if (schoolRepository != null) {
        await schoolRepository!.updateSchoolPlan(
          schoolId,
          plan,
          activationCode,
        );
        _schools = await schoolRepository!.getAll();
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Teachers.
  Future<bool> createTeacher(TeacherModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      await teacherRepository.create(model);
      _teachers.removeWhere((t) => t.id == model.id);
      _teachers.add(model);
      _teachers.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncTeachersCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateTeacher(TeacherModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      await teacherRepository.update(model);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      final idx = _teachers.indexWhere((t) => t.id == model.id);
      if (idx != -1) {
        _teachers[idx] = model;
      } else {
        _teachers.add(model);
      }
      _teachers.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _syncTeachersCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteTeacher(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      final schoolId = _currentSchoolId;
      if (schoolId == null || schoolId.isEmpty) {
        throw Exception('Sekolah aktif tidak ditemukan.');
      }
      if (teacherRepository is SchoolScopedTeacherRepository) {
        await (teacherRepository as SchoolScopedTeacherRepository).deactivate(
          id,
          schoolId,
        );
      } else {
        await teacherRepository.delete(id);
      }
      _teachers.removeWhere((t) => t.id == id);
      _syncTeachersCache();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void updateTeacherFromUser(UserModel user) {
    final index = _teachers.indexWhere(
      (t) =>
          t.id == user.id ||
          (user.email.isNotEmpty &&
              t.email.toLowerCase() == user.email.toLowerCase()),
    );
    if (index != -1) {
      _teachers[index] = _teachers[index].copyWith(
        name: user.fullName,
        nip: user.nip,
        clearNip: user.nip == null || user.nip!.isEmpty,
        position: user.position ?? _teachers[index].position,
        address: user.address ?? _teachers[index].address,
        phoneNumber: user.phoneNumber ?? _teachers[index].phoneNumber,
        photoUrl: user.photoUrl,
      );
      if (_currentSchoolId != null && _currentSchoolId!.isNotEmpty) {
        CacheService().remove('teachers_$_currentSchoolId');
      }
      notifyListeners();
    }
  }

  // Students.
  Future<void> loadStudentsForClass(String classId) async {
    final cacheKey = 'students_$classId';
    if (_currentStudentsClassId != classId) {
      _currentStudentsClassId = classId;
      _students = [];
    }
    if (_students.isEmpty) {
      try {
        final cached = await CacheService().loadList(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          _students = cached.map((s) => StudentModel.fromJson(s)).toList();
          _students.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          _isLoading = false;
          notifyListeners();
        }
      } catch (_) {}
    }

    if (ConnectivityService.instance.isOffline) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = _students.isEmpty;
    _errorMessage = null;
    notifyListeners();
    try {
      final fresh = await studentRepository.getAllByClass(classId);
      _students = fresh;
      _students.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      try {
        CacheService().save(cacheKey, _students.map((e) => e.toJson()).toList());
      } catch (_) {}
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createStudent(StudentModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final finalModel =
          (_currentSchoolId != null &&
              _currentSchoolId!.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: _currentSchoolId)
          : model;
      await studentRepository.create(finalModel);
      _students.removeWhere((s) => s.id == finalModel.id);
      _students.add(finalModel);
      _students.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final cIdx = _classes.indexWhere((c) => c.id == finalModel.classId);
      if (cIdx != -1) {
        _classes[cIdx] = _classes[cIdx].copyWith(studentCount: _classes[cIdx].studentCount + 1);
        _syncClassesCache();
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateStudent(StudentModel model) async {
    _isLoading = true;
    notifyListeners();
    try {
      final finalModel =
          (_currentSchoolId != null &&
              _currentSchoolId!.isNotEmpty &&
              (model.schoolId == null || model.schoolId!.isEmpty))
          ? model.copyWith(schoolId: _currentSchoolId)
          : model;
      await studentRepository.update(finalModel);
      final idx = _students.indexWhere((s) => s.id == finalModel.id);
      if (idx != -1) {
        _students[idx] = finalModel;
      } else {
        _students.add(finalModel);
      }
      _students.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteStudent(String id, String classId) async {
    _isLoading = true;
    notifyListeners();
    try {
      await studentRepository.delete(id);
      _students.removeWhere((s) => s.id == id);
      final cIdx = _classes.indexWhere((c) => c.id == classId);
      if (cIdx != -1 && _classes[cIdx].studentCount > 0) {
        _classes[cIdx] = _classes[cIdx].copyWith(studentCount: _classes[cIdx].studentCount - 1);
        _syncClassesCache();
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createMultipleStudents(
    List<StudentModel> models,
    String classId,
  ) async {
    if (models.isEmpty) return true;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final finalModels = models.map((m) {
        return (_currentSchoolId != null &&
                _currentSchoolId!.isNotEmpty &&
                (m.schoolId == null || m.schoolId!.isEmpty))
            ? m.copyWith(schoolId: _currentSchoolId)
            : m;
      }).toList();

      if (studentRepository is SupabaseStudentRepository) {
        await (studentRepository as SupabaseStudentRepository).createMultiple(
          finalModels,
        );
      } else {
        for (final m in finalModels) {
          await studentRepository.create(m);
        }
      }

      // Invalidate class cache so student_count is fresh
      final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(
        _currentSchoolId,
      );
      await CacheService().remove('classes_${cleanSchoolId ?? "all"}');

      _students = await studentRepository.getAllByClass(classId);
      _classes = await classRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<List<StudentAcademicHistoryModel>> getStudentHistories(
    String studentId,
  ) async {
    try {
      return await studentRepository.getStudentHistories(studentId);
    } catch (e) {
      _errorMessage = e.toString();
      return <StudentAcademicHistoryModel>[];
    }
  }

  Future<Map<String, dynamic>> processStudentPromotions({
    required String sourcePeriodId,
    required String sourceClassId,
    String? targetPeriodId,
    String? targetClassId,
    required List<Map<String, dynamic>> items,
    DateTime? transferDate,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final schoolId = _currentSchoolId;
      if (schoolId == null || schoolId.isEmpty) {
        throw Exception('Konteks sekolah aktif tidak ditemukan.');
      }

      final result = await studentRepository.processPromotions(
        schoolId: schoolId,
        sourcePeriodId: sourcePeriodId,
        sourceClassId: sourceClassId,
        targetPeriodId: targetPeriodId,
        targetClassId: targetClassId,
        items: items,
        transferDate: transferDate,
      );

      // Invalidate class cache so counts and list are fresh
      final cleanSchoolId = AppHelper.parseSingleCleanSchoolId(
        _currentSchoolId,
      );
      await CacheService().remove('classes_${cleanSchoolId ?? "all"}');

      // Refresh classes list
      _classes = await classRepository.getAll(_currentSchoolId);
      // Refresh students list for source class
      _students = await studentRepository.getAllByClass(sourceClassId);

      return result;
    } catch (e) {
      _errorMessage = e.toString();
      return {'success': false, 'message': e.toString()};
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultiplePeriods(List<String> ids) async {
    _isLoading = true;
    notifyListeners();
    try {
      for (final id in ids) {
        await periodRepository.delete(id);
      }
      _periods = await periodRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleSubjects(List<String> ids) async {
    _isLoading = true;
    notifyListeners();
    try {
      for (final id in ids) {
        await subjectRepository.delete(id);
      }
      _subjects = await subjectRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleHours(List<String> ids) async {
    _isLoading = true;
    notifyListeners();
    try {
      for (final id in ids) {
        await hourRepository.delete(id);
      }
      _hours = await hourRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleClasses(List<String> ids) async {
    _isLoading = true;
    notifyListeners();
    try {
      for (final id in ids) {
        await classRepository.delete(id);
      }
      _classes = await classRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleTeachers(List<String> ids) async {
    _isLoading = true;
    notifyListeners();
    try {
      final schoolId = _currentSchoolId;
      if (schoolId == null || schoolId.isEmpty) {
        throw Exception('Sekolah aktif tidak ditemukan.');
      }
      if (teacherRepository is SchoolScopedTeacherRepository) {
        await (teacherRepository as SchoolScopedTeacherRepository)
            .deactivateMultiple(ids, schoolId);
      } else {
        await teacherRepository.deleteMultiple(ids);
      }
      await CacheService().remove('teachers_$schoolId');
      _teachers = await teacherRepository.getAllForSchool(schoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMultipleStudents(List<String> ids, String classId) async {
    _isLoading = true;
    notifyListeners();
    try {
      for (final id in ids) {
        await studentRepository.delete(id);
      }
      _students = await studentRepository.getAllByClass(classId);
      _classes = await classRepository.getAll(_currentSchoolId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
