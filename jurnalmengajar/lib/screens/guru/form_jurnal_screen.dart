import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/master_data_provider.dart';
import '../../providers/schedule_provider.dart';
import '../../providers/journal_provider.dart';
import '../../providers/auth_provider.dart';
import '../../models/schedule_model.dart';
import '../../models/journal_model.dart';
import '../../models/journal_attachment_model.dart';
import '../../models/class_model.dart';
import '../../models/subject_model.dart';
import '../../models/student_model.dart';
import '../../models/teacher_model.dart';
import '../../models/hour_model.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/utils/helper.dart';
import '../../core/utils/schedule_grouper.dart';
import '../../services/nobox_wa_service.dart';
import '../../core/services/cache_service.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/sync_queue_service.dart';

class FormJurnalScreen extends StatefulWidget {
  final String scheduleId;
  final String? dateStr;
  final String? journalId;
  const FormJurnalScreen({
    super.key,
    required this.scheduleId,
    this.dateStr,
    this.journalId,
  });

  @override
  State<FormJurnalScreen> createState() => _FormJurnalScreenState();
}

class _FormJurnalScreenState extends State<FormJurnalScreen> {
  final _formKey = GlobalKey<FormState>();
  final _learningObjectiveController = TextEditingController();
  final _materialController = TextEditingController();
  final _noteController = TextEditingController();
  final _sickNamesController = TextEditingController();
  final _permissionNamesController = TextEditingController();
  final _alphaNamesController = TextEditingController();
  final _studentSearchController = TextEditingController();
  String _studentSearchQuery = '';

  int _sickCount = 0;
  int _permissionCount = 0;
  int _alphaCount = 0;

  final Map<String, String> _studentAttendance = {};

  /// Multi-image support (max 3)
  final List<Uint8List> _imageBytesList = [];
  final List<String> _imageNamesList = [];
  final List<String> _existingImageUrls = []; // URLs existing saat edit
  static const int _maxImages = 3;
  final ImagePicker _picker = ImagePicker();

  JournalModel? _existingJournal;
  bool _isEditing = false;
  String? _selectedScheduleId;
  bool _isSaving = false;
  String _teacherAttendanceStatus = 'hadir'; // 'hadir' | 'sakit' | 'izin'
  bool _applyToAllSchedulesToday = false;

  @override
  void initState() {
    super.initState();
    _selectedScheduleId = widget.scheduleId.isNotEmpty
        ? widget.scheduleId
        : null;

    _learningObjectiveController.addListener(_autoSaveDraft);
    _materialController.addListener(_autoSaveDraft);
    _noteController.addListener(_autoSaveDraft);
    _sickNamesController.addListener(_autoSaveDraft);
    _permissionNamesController.addListener(_autoSaveDraft);
    _alphaNamesController.addListener(_autoSaveDraft);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final scheduleProvider = Provider.of<ScheduleProvider>(
        context,
        listen: false,
      );

      final journalProvider = Provider.of<JournalProvider>(
        context,
        listen: false,
      );

      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );

      DateTime? targetDate;
      if (widget.dateStr != null) {
        try {
          targetDate = DateTime.parse(widget.dateStr!);
        } catch (_) {}
      }

      // If no scheduleId provided (e.g. opened via Tambah Task), auto-select first schedule for target date
      if (_selectedScheduleId == null || _selectedScheduleId!.isEmpty) {
        final authProvider = Provider.of<AuthProvider>(context, listen: false);
        final currentUser = authProvider.currentUser;
        if (currentUser != null) {
          final teacher = masterProvider.teachers.firstWhere(
            (t) => t.email.toLowerCase() == currentUser.email.toLowerCase(),
            orElse: () => TeacherModel(
              id: '',
              name: '',
              position: '',
              address: '',
              phoneNumber: '',
              email: '',
            ),
          );
          if (teacher.id.isNotEmpty && targetDate != null) {
            scheduleProvider.setSchoolId(authProvider.activeSchoolId);
            await scheduleProvider.loadTeacherSchedules(teacher.id, targetDate);
          }
        }

        final availableSchedules = scheduleProvider.cachedTeacherSchedules
            .where((s) {
              if (!s.isActive) return false;
              if (targetDate != null) {
                return s.date.year == targetDate.year &&
                    s.date.month == targetDate.month &&
                    s.date.day == targetDate.day;
              }
              return true;
            })
            .toList();

        if (availableSchedules.isNotEmpty) {
          setState(() {
            _selectedScheduleId = availableSchedules.first.id;
          });
        }
      }

      final activeId = _selectedScheduleId ?? widget.scheduleId;
      JournalModel? existing;

      // 1. Try finding by journalId
      if (widget.journalId != null && widget.journalId!.isNotEmpty) {
        try {
          existing = journalProvider.teacherJournals.firstWhere(
            (j) => j.id == widget.journalId,
            orElse: () => journalProvider.journals.firstWhere(
              (j) => j.id == widget.journalId,
            ),
          );
        } catch (_) {}
      }

      // 2. Try finding in loaded journals by scheduleId and date
      if (existing == null && activeId.isNotEmpty) {
        try {
          existing = journalProvider.teacherJournals.firstWhere(
            (j) {
              final sameSchedule = j.scheduleId == activeId;
              if (targetDate != null) {
                return sameSchedule &&
                    j.date.year == targetDate.year &&
                    j.date.month == targetDate.month &&
                    j.date.day == targetDate.day;
              }
              return sameSchedule;
            },
            orElse: () => journalProvider.journals.firstWhere((j) {
              final sameSchedule = j.scheduleId == activeId;
              if (targetDate != null) {
                return sameSchedule &&
                    j.date.year == targetDate.year &&
                    j.date.month == targetDate.month &&
                    j.date.day == targetDate.day;
              }
              return sameSchedule;
            }),
          );
        } catch (_) {}

        // 3. Fallback DB lookup
        existing ??= await journalProvider.getJournalForSchedule(
          activeId,
          date: targetDate,
        );
      }

      ScheduleModel? schedule;
      if (activeId.isNotEmpty) {
        try {
          schedule = scheduleProvider.cachedTeacherSchedules.firstWhere(
            (s) => s.id == activeId,
            orElse: () => scheduleProvider.schedules.firstWhere(
              (s) => s.id == activeId,
              orElse: () => scheduleProvider.teacherSchedulesForSelectedDate
                  .firstWhere((s) => s.id == activeId),
            ),
          );
        } catch (_) {}
      }

      if (schedule == null && activeId.isNotEmpty && mounted) {
        await scheduleProvider.loadAllSchedules();
        try {
          schedule = scheduleProvider.schedules.firstWhere(
            (s) => s.id == activeId,
          );
        } catch (_) {}
      }

      if (schedule != null && mounted) {
        await masterProvider.loadStudentsForClass(schedule.classId);

        if (existing != null) {
          final journalData = existing;
          setState(() {
            _existingJournal = journalData;
            _isEditing = true;
            _teacherAttendanceStatus = journalData.teacherAttendanceStatus;
            _learningObjectiveController.text =
                journalData.learningObjective ?? '';
            _materialController.text = journalData.material;

            // Parse structured note if it exists
            final fullNote = journalData.note;
            String parsedSickNames = '';
            String parsedPermissionNames = '';
            String parsedAlphaNames = '';
            String parsedGeneralNote = '';

            if (fullNote != null) {
              if (fullNote.contains('Keterangan Absensi:')) {
                final parts = fullNote.split('\n\nCatatan Pembelajaran:\n');
                final absencePart = parts[0];
                if (parts.length > 1) {
                  parsedGeneralNote = parts[1];
                } else {
                  if (fullNote.contains('Catatan Pembelajaran:')) {
                    final notesParts = fullNote.split(
                      'Catatan Pembelajaran:\n',
                    );
                    if (notesParts.length > 1) {
                      parsedGeneralNote = notesParts[1];
                    }
                  }
                }

                final lines = absencePart.split('\n');
                for (final line in lines) {
                  if (line.startsWith('Sakit (')) {
                    final colonIndex = line.indexOf('): ');
                    if (colonIndex != -1) {
                      parsedSickNames = line.substring(colonIndex + 3);
                    }
                  } else if (line.startsWith('Izin (')) {
                    final colonIndex = line.indexOf('): ');
                    if (colonIndex != -1) {
                      parsedPermissionNames = line.substring(colonIndex + 3);
                    }
                  } else if (line.startsWith('Alfa (') ||
                      line.startsWith('Alpa (')) {
                    final colonIndex = line.indexOf('): ');
                    if (colonIndex != -1) {
                      parsedAlphaNames = line.substring(colonIndex + 3);
                    }
                  }
                }
              } else {
                parsedGeneralNote = fullNote;
              }
            }

            _noteController.text = parsedGeneralNote;
            _sickNamesController.text = parsedSickNames;
            _permissionNamesController.text = parsedPermissionNames;
            _alphaNamesController.text = parsedAlphaNames;

            _sickCount = journalData.sickCount;
            _permissionCount = journalData.permissionCount;
            _alphaCount = journalData.alphaCount;

            final sickNames = parsedSickNames
                .split(',')
                .map((e) => e.trim().toLowerCase())
                .toList();
            final permNames = parsedPermissionNames
                .split(',')
                .map((e) => e.trim().toLowerCase())
                .toList();
            final alphaNames = parsedAlphaNames
                .split(',')
                .map((e) => e.trim().toLowerCase())
                .toList();

            for (final s in masterProvider.students) {
              final sName = s.name.trim().toLowerCase();
              if (sickNames.contains(sName)) {
                _studentAttendance[s.id] = 'S';
              } else if (permNames.contains(sName)) {
                _studentAttendance[s.id] = 'I';
              } else if (alphaNames.contains(sName)) {
                _studentAttendance[s.id] = 'A';
              } else {
                _studentAttendance[s.id] = 'H';
              }
            }

            // Restore existing attachment URLs into list
            if (journalData.attachmentUrl != null &&
                journalData.attachmentUrl!.isNotEmpty) {
              _existingImageUrls.addAll(
                journalData.attachmentUrl!
                    .split(',')
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty),
              );
            } else if (journalData.attachment?.filePath != null) {
              _existingImageUrls.add(journalData.attachment!.filePath);
            }
          });
        } else {
          // Restore saved draft if user previously typed on weak signal
          final draft = await CacheService().loadMap('draft_journal_$activeId');
          if (draft != null && mounted) {
            setState(() {
              _teacherAttendanceStatus =
                  draft['teacherAttendanceStatus']?.toString() ?? 'hadir';
              _learningObjectiveController.text =
                  draft['learningObjective']?.toString() ?? '';
              _materialController.text = draft['material']?.toString() ?? '';
              _noteController.text = draft['note']?.toString() ?? '';
              _sickNamesController.text = draft['sickNames']?.toString() ?? '';
              _permissionNamesController.text =
                  draft['permissionNames']?.toString() ?? '';
              _alphaNamesController.text =
                  draft['alphaNames']?.toString() ?? '';
              _sickCount = draft['sickCount'] as int? ?? 0;
              _permissionCount = draft['permissionCount'] as int? ?? 0;
              _alphaCount = draft['alphaCount'] as int? ?? 0;
              if (draft['studentAttendance'] != null &&
                  draft['studentAttendance'] is Map) {
                final rawAtt = draft['studentAttendance'] as Map;
                rawAtt.forEach((k, v) {
                  _studentAttendance[k.toString()] = v.toString();
                });
              }
              for (final s in masterProvider.students) {
                _studentAttendance.putIfAbsent(s.id, () => 'H');
              }
            });
          } else {
            setState(() {
              for (final s in masterProvider.students) {
                _studentAttendance[s.id] = 'H';
              }
            });
          }
        }
      }
    });
  }

  void _autoSaveDraft() {
    final activeId = _selectedScheduleId ?? widget.scheduleId;
    if (activeId.isEmpty || _isEditing) return;

    CacheService().save('draft_journal_$activeId', {
      'teacherAttendanceStatus': _teacherAttendanceStatus,
      'learningObjective': _learningObjectiveController.text,
      'material': _materialController.text,
      'note': _noteController.text,
      'sickNames': _sickNamesController.text,
      'permissionNames': _permissionNamesController.text,
      'alphaNames': _alphaNamesController.text,
      'sickCount': _sickCount,
      'permissionCount': _permissionCount,
      'alphaCount': _alphaCount,
      'studentAttendance': _studentAttendance,
    });
  }

  @override
  void dispose() {
    _learningObjectiveController.removeListener(_autoSaveDraft);
    _materialController.removeListener(_autoSaveDraft);
    _noteController.removeListener(_autoSaveDraft);
    _sickNamesController.removeListener(_autoSaveDraft);
    _permissionNamesController.removeListener(_autoSaveDraft);
    _alphaNamesController.removeListener(_autoSaveDraft);
    _studentSearchController.dispose();
    _learningObjectiveController.dispose();
    _materialController.dispose();
    _noteController.dispose();
    _sickNamesController.dispose();
    _permissionNamesController.dispose();
    _alphaNamesController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final totalSlots = _existingImageUrls.length + _imageBytesList.length;
    if (totalSlots >= _maxImages) {
      AppHelper.showSnackBar(
        context,
        'Maksimal $_maxImages foto lampiran.',
        isError: true,
      );
      return;
    }
    try {
      final XFile? image = await _picker.pickImage(
        source: source,
        imageQuality: 70,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        setState(() {
          _imageBytesList.add(bytes);
          _imageNamesList.add(image.name);
        });
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal memilih gambar: $e',
          isError: true,
        );
      }
    }
  }

  /// Helper widget untuk satu tile foto dengan tombol hapus
  Widget _buildPhotoTile({
    required Widget child,
    required VoidCallback onDelete,
  }) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(width: 80.w, height: 80.w, child: child),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onDelete,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showImageSourceDialog() {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 20.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih Sumber Foto',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 12.h),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(8.r),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    color: Color(0xFF2563EB),
                  ),
                ),
                title: Text(
                  'Ambil Foto dari Kamera',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(8.r),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.photo_library_rounded,
                    color: Color(0xFF10B981),
                  ),
                ),
                title: Text(
                  'Pilih dari Galeri Foto / Dokumen',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitForm(ScheduleModel schedule) async {
    if (_isSaving) return;

    final targetDate =
        _existingJournal?.date ??
        (widget.dateStr != null
            ? (DateTime.tryParse(widget.dateStr!) ?? schedule.date)
            : schedule.date);
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final targetDateOnly = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    if (!_isEditing && targetDateOnly.isAfter(todayOnly)) {
      AppHelper.showSnackBar(
        context,
        'Belum bisa mengisi jurnal mengajar, tunggu sampai hari tersebut tiba.',
        isError: true,
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final isAbsence =
          _teacherAttendanceStatus == 'sakit' ||
          _teacherAttendanceStatus == 'izin';

      if (isAbsence) {
        final totalPhotos = _imageBytesList.length + _existingImageUrls.length;
        if (totalPhotos < 1) {
          AppHelper.showSnackBar(
            context,
            'Wajib melampirkan minimal 1 foto surat keterangan / izin!',
            isError: true,
          );
          return;
        }

        final journalProvider = Provider.of<JournalProvider>(
          context,
          listen: false,
        );
        final authProvider = Provider.of<AuthProvider>(context, listen: false);
        final effectiveSchoolId =
            authProvider.activeSchoolId ??
            schedule.schoolId ??
            _existingJournal?.schoolId;

        final absenceLabel = _teacherAttendanceStatus == 'sakit'
            ? '[GURU SAKIT] Surat Keterangan Dokter'
            : '[GURU IZIN] Surat Izin / Dispensasi';

        final customNote = _noteController.text.trim();
        final finalNote = customNote.isNotEmpty
            ? 'Keterangan: $customNote'
            : null;

        JournalAttachmentModel? attachment;
        if (_imageBytesList.isNotEmpty) {
          attachment = JournalAttachmentModel(
            id:
                _existingJournal?.attachment?.id ??
                'ja_${DateTime.now().millisecondsSinceEpoch}',
            filePath:
                _existingJournal?.attachment?.filePath ?? 'pending_upload',
            fileType: 'image',
            fileName: _imageNamesList.first,
          );
        } else if (_existingImageUrls.isNotEmpty) {
          attachment = _existingJournal?.attachment;
        }

        final targetDate =
            _existingJournal?.date ??
            (widget.dateStr != null
                ? (DateTime.tryParse(widget.dateStr!) ?? schedule.date)
                : schedule.date);

        bool success = false;
        String? primaryJournalId;

        if (_isEditing) {
          final updatedJournal = JournalModel(
            id: _existingJournal!.id,
            scheduleId: schedule.id,
            date: targetDate,
            teachingHour: schedule.teachingHour,
            classId: schedule.classId,
            subjectId: schedule.subjectId,
            teacherId: schedule.teacherId,
            material: absenceLabel,
            sickCount: 0,
            permissionCount: 0,
            alphaCount: 0,
            note: finalNote,
            attachment: attachment,
            status: 'pending',
            attachmentUrl: _existingImageUrls.isNotEmpty
                ? _existingImageUrls.join(',')
                : null,
            rejectionNote: null,
            schoolId: effectiveSchoolId,
            teacherAttendanceStatus: _teacherAttendanceStatus,
          );

          success = await journalProvider.updateJournal(
            updatedJournal,
            imageBytesList: _imageBytesList,
            imageNamesList: _imageNamesList,
          );
          primaryJournalId = updatedJournal.id;
        } else {
          final newJournal = JournalModel(
            id: '',
            scheduleId: schedule.id,
            date: targetDate,
            teachingHour: schedule.teachingHour,
            classId: schedule.classId,
            subjectId: schedule.subjectId,
            teacherId: schedule.teacherId,
            material: absenceLabel,
            sickCount: 0,
            permissionCount: 0,
            alphaCount: 0,
            note: finalNote,
            attachment: attachment,
            status: 'pending',
            schoolId: effectiveSchoolId,
            teacherAttendanceStatus: _teacherAttendanceStatus,
          );

          success = await journalProvider.createJournal(
            newJournal,
            imageBytesList: _imageBytesList,
            imageNamesList: _imageNamesList,
          );
        }

        if (success && mounted) {
          if (SyncQueueService.instance.isSchedulePendingSync(schedule.id) ||
              ConnectivityService.instance.isOffline) {
            AppHelper.showSnackBar(
              context,
              'Mode Offline: Jurnal disimpan di antrean perangkat dan akan otomatis diunggah saat internet terhubung kembali.',
            );
            CacheService().remove('draft_journal_${schedule.id}');
            if (context.canPop()) {
              context.pop();
            }
            return;
          }
          // Jika lampiran gagal sebagian, provider mengisi errorMessage walau return true.
          // Jangan klaim sukses penuh sebelum cek ini.
          final primaryPartialError = journalProvider.errorMessage;
          CacheService().remove('draft_journal_${schedule.id}');

          // Multi-schedule batch apply if checked
          int batchFailCount = 0;
          int batchTotal = 0;
          if (_applyToAllSchedulesToday) {
            final scheduleProvider = Provider.of<ScheduleProvider>(
              context,
              listen: false,
            );
            final sourceSchedules =
                scheduleProvider.cachedTeacherSchedules.isNotEmpty
                ? scheduleProvider.cachedTeacherSchedules
                : (scheduleProvider.teacherSchedulesForSelectedDate.isNotEmpty
                      ? scheduleProvider.teacherSchedulesForSelectedDate
                      : scheduleProvider.schedules);
            final availableSchedules = sourceSchedules.where((s) {
              if (!s.isActive) return false;
              return s.date.year == targetDate.year &&
                  s.date.month == targetDate.month &&
                  s.date.day == targetDate.day;
            }).toList();

            final availableGroups = groupDailySchedules(availableSchedules);

            // Fetch created/updated primary journal to get uploaded attachment & URL
            JournalModel? primaryJournal;
            try {
              if (primaryJournalId != null && primaryJournalId.isNotEmpty) {
                primaryJournal = journalProvider.teacherJournals.firstWhere(
                  (j) => j.id == primaryJournalId,
                );
              }
            } catch (_) {}
            primaryJournal ??= await journalProvider.getJournalForSchedule(
              schedule.id,
              date: targetDate,
            );

            final uploadedUrl =
                primaryJournal?.attachmentUrl ??
                (_existingImageUrls.isNotEmpty
                    ? _existingImageUrls.join(',')
                    : null);
            final sharedAttachment = primaryJournal?.attachment ?? attachment;

            for (final otherGroup in availableGroups) {
              if (otherGroup.scheduleIds.contains(schedule.id) ||
                  otherGroup.primarySchedule.id == schedule.id) {
                continue; // Skip the schedule session we just saved
              }

              final otherSched = otherGroup.primarySchedule;

              // Check if journal already exists for this other schedule group on targetDate
              JournalModel? existingOther;
              for (final j in journalProvider.teacherJournals) {
                final sameDate =
                    j.date.year == targetDate.year &&
                    j.date.month == targetDate.month &&
                    j.date.day == targetDate.day;
                final sameSchedule =
                    j.scheduleId == otherSched.id ||
                    otherGroup.scheduleIds.contains(j.scheduleId) ||
                    (j.classId == otherSched.classId &&
                        j.subjectId == otherSched.subjectId);
                if (sameDate && sameSchedule) {
                  existingOther = j;
                  break;
                }
              }

              existingOther ??= await journalProvider.getJournalForSchedule(
                otherSched.id,
                date: targetDate,
              );

              batchTotal++;
              bool otherOk = false;
              if (existingOther != null) {
                final updatedOther = JournalModel(
                  id: existingOther.id,
                  scheduleId: otherSched.id,
                  date: targetDate,
                  teachingHour: otherSched.teachingHour,
                  classId: otherSched.classId,
                  subjectId: otherSched.subjectId,
                  teacherId: otherSched.teacherId,
                  material: absenceLabel,
                  sickCount: existingOther.sickCount,
                  permissionCount: existingOther.permissionCount,
                  alphaCount: existingOther.alphaCount,
                  note: finalNote,
                  attachment: sharedAttachment,
                  attachmentUrl: uploadedUrl,
                  status: 'pending',
                  rejectionNote: null,
                  schoolId: effectiveSchoolId,
                  teacherAttendanceStatus: _teacherAttendanceStatus,
                );
                otherOk = await journalProvider.updateJournal(updatedOther);
              } else {
                final multiJournal = JournalModel(
                  id: '',
                  scheduleId: otherSched.id,
                  date: targetDate,
                  teachingHour: otherSched.teachingHour,
                  classId: otherSched.classId,
                  subjectId: otherSched.subjectId,
                  teacherId: otherSched.teacherId,
                  material: absenceLabel,
                  sickCount: 0,
                  permissionCount: 0,
                  alphaCount: 0,
                  note: finalNote,
                  attachment: sharedAttachment,
                  attachmentUrl: uploadedUrl,
                  status: 'pending',
                  schoolId: effectiveSchoolId,
                  teacherAttendanceStatus: _teacherAttendanceStatus,
                );
                otherOk = await journalProvider.createJournal(multiJournal);
              }
              if (!otherOk) batchFailCount++;

              CacheService().remove('draft_journal_${otherSched.id}');
              for (final sid in otherGroup.scheduleIds) {
                CacheService().remove('draft_journal_$sid');
              }
            }

            if (schedule.teacherId.isNotEmpty) {
              journalProvider.setSchoolId(authProvider.activeSchoolId);
              await journalProvider.loadTeacherJournals(schedule.teacherId);
            }
          }

          if (mounted) {
            if (primaryPartialError != null && primaryPartialError.isNotEmpty) {
              AppHelper.showSnackBar(
                context,
                primaryPartialError,
                isError: true,
              );
            } else if (batchFailCount > 0) {
              AppHelper.showSnackBar(
                context,
                'Jurnal utama tersimpan, namun $batchFailCount dari $batchTotal jadwal lain gagal diterapkan. Silakan cek ulang.',
                isError: true,
              );
            } else {
              AppHelper.showSnackBar(
                context,
                _applyToAllSchedulesToday
                    ? 'Surat ${_teacherAttendanceStatus == "sakit" ? "sakit" : "izin"} berhasil diterapkan untuk seluruh jadwal hari ini!'
                    : (_isEditing
                          ? 'Surat keterangan berhasil diperbarui & dikirim!'
                          : 'Surat ${_teacherAttendanceStatus == "sakit" ? "sakit" : "izin"} berhasil dikirim untuk verifikasi!'),
              );
            }
            if (context.canPop()) {
              context.pop();
            }
          }
        } else if (mounted) {
          AppHelper.showSnackBar(
            context,
            journalProvider.errorMessage ??
                (_isEditing
                    ? 'Gagal memperbarui surat keterangan.'
                    : 'Gagal menyimpan surat keterangan.'),
            isError: true,
          );
        }
        return;
      }

      // Normal teaching journal flow (hadir)
      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );
      final sickNamesList = masterProvider.students
          .where((s) => _studentAttendance[s.id] == 'S')
          .map((s) => s.name)
          .toList();
      final permNamesList = masterProvider.students
          .where((s) => _studentAttendance[s.id] == 'I')
          .map((s) => s.name)
          .toList();
      final alphaNamesList = masterProvider.students
          .where((s) => _studentAttendance[s.id] == 'A')
          .map((s) => s.name)
          .toList();

      _sickCount = sickNamesList.length;
      _permissionCount = permNamesList.length;
      _alphaCount = alphaNamesList.length;

      _sickNamesController.text = sickNamesList.join(', ');
      _permissionNamesController.text = permNamesList.join(', ');
      _alphaNamesController.text = alphaNamesList.join(', ');

      if (_formKey.currentState!.validate()) {
        final totalPhotos = _imageBytesList.length + _existingImageUrls.length;
        if (totalPhotos < 1) {
          AppHelper.showSnackBar(
            context,
            'Wajib melampirkan minimal 1 foto kegiatan pembelajaran!',
            isError: true,
          );
          return;
        }

        final journalProvider = Provider.of<JournalProvider>(
          context,
          listen: false,
        );
        final authProvider = Provider.of<AuthProvider>(context, listen: false);
        _formKey.currentState!.save();

        // Build first attachment model (for legacy compat)
        JournalAttachmentModel? attachment;
        final hasNewImages = _imageBytesList.isNotEmpty;
        final hasExisting = _existingImageUrls.isNotEmpty;
        if (hasNewImages) {
          attachment = JournalAttachmentModel(
            id:
                _existingJournal?.attachment?.id ??
                'ja_${DateTime.now().millisecondsSinceEpoch}',
            filePath:
                _existingJournal?.attachment?.filePath ?? 'pending_upload',
            fileType: 'image',
            fileName: _imageNamesList.first,
          );
        } else if (hasExisting) {
          attachment = _existingJournal?.attachment;
        }

        // Construct structured note
        String? combinedNote;
        final absenceDetails = <String>[];
        if (_sickCount > 0 && _sickNamesController.text.trim().isNotEmpty) {
          absenceDetails.add(
            'Sakit ($_sickCount siswa): ${_sickNamesController.text.trim()}',
          );
        }
        if (_permissionCount > 0 &&
            _permissionNamesController.text.trim().isNotEmpty) {
          absenceDetails.add(
            'Izin ($_permissionCount siswa): ${_permissionNamesController.text.trim()}',
          );
        }
        if (_alphaCount > 0 && _alphaNamesController.text.trim().isNotEmpty) {
          absenceDetails.add(
            'Alpa ($_alphaCount siswa): ${_alphaNamesController.text.trim()}',
          );
        }

        final generalNote = _noteController.text.trim();
        if (absenceDetails.isNotEmpty) {
          combinedNote = 'Keterangan Absensi:\n${absenceDetails.join('\n')}';
          if (generalNote.isNotEmpty) {
            combinedNote =
                '$combinedNote\n\nCatatan Pembelajaran:\n$generalNote';
          }
        } else {
          combinedNote = generalNote.isEmpty ? null : generalNote;
        }

        final effectiveSchoolId =
            authProvider.activeSchoolId ??
            schedule.schoolId ??
            _existingJournal?.schoolId;

        if (_isEditing) {
          final updatedJournal = JournalModel(
            id: _existingJournal!.id,
            scheduleId: schedule.id,
            date: _existingJournal!.date,
            teachingHour: schedule.teachingHour,
            classId: schedule.classId,
            subjectId: schedule.subjectId,
            teacherId: schedule.teacherId,
            learningObjective:
                _learningObjectiveController.text.trim().isNotEmpty
                ? _learningObjectiveController.text.trim()
                : null,
            material: _materialController.text.trim(),
            sickCount: _sickCount,
            permissionCount: _permissionCount,
            alphaCount: _alphaCount,
            note: combinedNote,
            attachment: attachment,
            status: 'pending', // Reset status to pending when revised!
            attachmentUrl: _existingImageUrls.isNotEmpty
                ? _existingImageUrls.join(',')
                : null,
            rejectionNote: null, // Clear rejection note when revised!
            schoolId: effectiveSchoolId,
            teacherAttendanceStatus: 'hadir',
          );

          final success = await journalProvider.updateJournal(
            updatedJournal,
            imageBytesList: _imageBytesList,
            imageNamesList: _imageNamesList,
          );

          if (success && mounted) {
            final cls = masterProvider.classes.firstWhere(
              (c) => c.id == schedule.classId,
              orElse: () => ClassModel(
                id: '',
                name: 'Kelas',
                periodId: '',
                studentCount: 0,
              ),
            );
            final subject = masterProvider.subjects.firstWhere(
              (s) => s.id == schedule.subjectId,
              orElse: () =>
                  SubjectModel(id: '', name: 'Mata Pelajaran', isActive: true),
            );

            final targetSchoolId =
                effectiveSchoolId ??
                context.read<AuthProvider>().activeSchoolId ??
                schedule.schoolId ??
                _existingJournal?.schoolId;
            final currentUserId = context.read<AuthProvider>().currentUser?.id;

            // Trigger Nobox AI WhatsApp Student Absence notifications (Sakit / Izin / Alpa)
            final absenceFutures = <Future<bool>>[];
            int absentCount = 0;
            for (final entry in _studentAttendance.entries) {
              final studentId = entry.key;
              final status = entry.value;
              if (status == 'S' || status == 'I' || status == 'A') {
                absentCount++;
                final student = masterProvider.students.firstWhere(
                  (s) => s.id == studentId,
                  orElse: () => StudentModel(
                    id: studentId,
                    classId: schedule.classId,
                    name: 'Siswa',
                  ),
                );
                absenceFutures.add(
                  NoboxWaService.sendAbsenceNotification(
                    student: student,
                    statusType: status,
                    classModel: cls,
                    subjectModel: subject,
                    date: updatedJournal.date,
                    schoolId: targetSchoolId,
                    userId: currentUserId,
                  ),
                );
              }
            }

            if (absenceFutures.isNotEmpty) {
              try {
                final waResults = await Future.wait(absenceFutures);
                final waOk = waResults.where((e) => e == true).length;
                // Simpan hasil untuk pesan jujur di bawah (tidak klaim terkirim jika gagal).
                absentCount = waOk;
                if (waOk < waResults.length) {
                  debugPrint(
                    'Sebagian notifikasi WA gagal: $waOk/${waResults.length} berhasil',
                  );
                }
              } catch (_) {
                // Jika WA gagal total, jurnal tetap sukses — jangan klaim WA terkirim.
                absentCount = 0;
              }
            }

            if (!mounted) return;

            if (SyncQueueService.instance.isSchedulePendingSync(schedule.id) ||
                ConnectivityService.instance.isOffline) {
              AppHelper.showSnackBar(
                context,
                'Jurnal tersimpan offline. Akan diunggah otomatis saat kembali online.',
              );
            } else if (journalProvider.errorMessage != null) {
              AppHelper.showSnackBar(
                context,
                journalProvider.errorMessage!,
                isError: true,
              );
            } else {
              final msg = absentCount > 0
                  ? 'Revisi jurnal berhasil dikirim & notifikasi WA otomatis dikirim ke orang tua ($absentCount siswa)!'
                  : (_studentAttendance.values.any(
                          (v) => v == 'S' || v == 'I' || v == 'A',
                        )
                        ? 'Revisi jurnal berhasil dikirim! (Notifikasi WA gagal dikirim, jurnal tetap tersimpan)'
                        : 'Revisi jurnal berhasil dikirim!');
              AppHelper.showSnackBar(context, msg);
            }
            if (context.canPop()) {
              context.pop();
            }
          } else if (mounted) {
            AppHelper.showSnackBar(
              context,
              journalProvider.errorMessage ?? 'Gagal menyimpan revisi jurnal.',
              isError: true,
            );
          }
        } else {
          final newJournal = JournalModel(
            id: '', // Will be generated in repository
            scheduleId: schedule.id,
            date: widget.dateStr != null
                ? DateTime.parse(widget.dateStr!)
                : schedule.date,
            teachingHour: schedule.teachingHour,
            classId: schedule.classId,
            subjectId: schedule.subjectId,
            teacherId: schedule.teacherId,
            learningObjective:
                _learningObjectiveController.text.trim().isNotEmpty
                ? _learningObjectiveController.text.trim()
                : null,
            material: _materialController.text.trim(),
            sickCount: _sickCount,
            permissionCount: _permissionCount,
            alphaCount: _alphaCount,
            note: combinedNote,
            attachment: attachment,
            status: 'pending',
            schoolId: effectiveSchoolId,
            teacherAttendanceStatus: 'hadir',
          );

          final success = await journalProvider.createJournal(
            newJournal,
            imageBytesList: _imageBytesList,
            imageNamesList: _imageNamesList,
          );

          if (success && mounted) {
            final cls = masterProvider.classes.firstWhere(
              (c) => c.id == schedule.classId,
              orElse: () => ClassModel(
                id: '',
                name: 'Kelas',
                periodId: '',
                studentCount: 0,
              ),
            );
            final subject = masterProvider.subjects.firstWhere(
              (s) => s.id == schedule.subjectId,
              orElse: () =>
                  SubjectModel(id: '', name: 'Mata Pelajaran', isActive: true),
            );

            final targetSchoolId =
                effectiveSchoolId ??
                context.read<AuthProvider>().activeSchoolId ??
                schedule.schoolId ??
                newJournal.schoolId;
            final currentUserId = context.read<AuthProvider>().currentUser?.id;

            // Trigger Nobox AI WhatsApp Student Absence notifications (Sakit / Izin / Alpa)
            final absenceFutures = <Future<bool>>[];
            int absentCount = 0;
            for (final entry in _studentAttendance.entries) {
              final studentId = entry.key;
              final status = entry.value;
              if (status == 'S' || status == 'I' || status == 'A') {
                absentCount++;
                final student = masterProvider.students.firstWhere(
                  (s) => s.id == studentId,
                  orElse: () => StudentModel(
                    id: studentId,
                    classId: schedule.classId,
                    name: 'Siswa',
                  ),
                );
                absenceFutures.add(
                  NoboxWaService.sendAbsenceNotification(
                    student: student,
                    statusType: status,
                    classModel: cls,
                    subjectModel: subject,
                    date: newJournal.date,
                    schoolId: targetSchoolId,
                    userId: currentUserId,
                  ),
                );
              }
            }

            if (absenceFutures.isNotEmpty) {
              try {
                final waResults = await Future.wait(absenceFutures);
                final waOk = waResults.where((e) => e == true).length;
                absentCount = waOk;
                if (waOk < waResults.length) {
                  debugPrint(
                    'Sebagian notifikasi WA gagal: $waOk/${waResults.length} berhasil',
                  );
                }
              } catch (_) {
                absentCount = 0;
              }
            }

            if (!mounted) return;

            if (SyncQueueService.instance.isSchedulePendingSync(schedule.id) ||
                ConnectivityService.instance.isOffline) {
              AppHelper.showSnackBar(
                context,
                'Jurnal tersimpan offline. Akan diunggah otomatis saat kembali online.',
              );
            } else if (journalProvider.errorMessage != null) {
              AppHelper.showSnackBar(
                context,
                journalProvider.errorMessage!,
                isError: true,
              );
            } else {
              final hasAbsent = _studentAttendance.values.any(
                (v) => v == 'S' || v == 'I' || v == 'A',
              );
              final msg = absentCount > 0
                  ? 'Jurnal berhasil dikirim & notifikasi WA otomatis dikirim ke orang tua ($absentCount siswa)!'
                  : (hasAbsent
                        ? 'Jurnal berhasil dikirim untuk verifikasi! (Notifikasi WA gagal dikirim, jurnal tetap tersimpan)'
                        : 'Jurnal berhasil dikirim untuk verifikasi!');
              AppHelper.showSnackBar(context, msg);
            }
            CacheService().remove('draft_journal_${schedule.id}');
            if (context.canPop()) {
              context.pop();
            }
          } else if (mounted) {
            AppHelper.showSnackBar(
              context,
              journalProvider.errorMessage ?? 'Gagal menyimpan jurnal.',
              isError: true,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Error submit form jurnal: $e');
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Terjadi kesalahan saat menyimpan jurnal: ${e.toString().replaceAll('Exception: ', '')}',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final masterProvider = context.watch<MasterDataProvider>();
    final scheduleProvider = context.watch<ScheduleProvider>();
    final journalProvider = context.watch<JournalProvider>();

    if (authProvider.currentUser?.isSoftDeleted == true ||
        authProvider.isActiveSchoolDeactivated) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'Revisi Jurnal' : 'Isi Jurnal'),
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24.w),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.all(18.r),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 44.r,
                      color: Colors.orange.shade700,
                    ),
                  ),
                  SizedBox(height: 20.h),
                  Text(
                    'Guru Dinonaktifkan di Sekolah Ini',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'Anda dinonaktifkan sebagai guru pada sekolah ini oleh admin '
                    'sekolah. Anda masih dapat melihat jadwal dan riwayat jurnal, '
                    'tetapi tidak dapat mengisi, mengubah, atau menghapus jurnal '
                    'di sekolah ini. Akun dan seluruh data Anda tetap tersimpan.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 13.sp,
                      height: 1.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 24.h),
                  ElevatedButton.icon(
                    onPressed: () => context.go('/guru/dashboard'),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Kembali ke Dashboard'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final activeId = _selectedScheduleId ?? widget.scheduleId;
    ScheduleModel? schedule;
    if (activeId.isNotEmpty) {
      try {
        schedule = scheduleProvider.cachedTeacherSchedules.firstWhere(
          (s) => s.id == activeId,
          orElse: () => scheduleProvider.schedules.firstWhere(
            (s) => s.id == activeId,
            orElse: () => scheduleProvider.teacherSchedulesForSelectedDate
                .firstWhere((s) => s.id == activeId),
          ),
        );
      } catch (_) {}
    }

    DateTime? targetDate;
    if (widget.dateStr != null) {
      try {
        targetDate = DateTime.parse(widget.dateStr!);
      } catch (_) {}
    }
    targetDate ??= _existingJournal?.date ?? schedule?.date;

    final sourceSchedules = scheduleProvider.cachedTeacherSchedules.isNotEmpty
        ? scheduleProvider.cachedTeacherSchedules
        : (scheduleProvider.teacherSchedulesForSelectedDate.isNotEmpty
              ? scheduleProvider.teacherSchedulesForSelectedDate
              : scheduleProvider.schedules);

    final availableSchedules = sourceSchedules.where((s) {
      if (!s.isActive) return false;
      if (targetDate != null) {
        return s.date.year == targetDate.year &&
            s.date.month == targetDate.month &&
            s.date.day == targetDate.day;
      }
      return true;
    }).toList();

    final availableGroupedSchedules = groupDailySchedules(availableSchedules);

    if (schedule == null && availableSchedules.isNotEmpty) {
      schedule = availableSchedules.first;
    }

    if (schedule == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'Revisi Jurnal' : 'Isi Jurnal'),
        ),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24.w),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.event_busy_rounded,
                  size: 64.r,
                  color: Colors.grey[400],
                ),
                SizedBox(height: 16.h),
                Text(
                  'Tidak Ada Jadwal',
                  style: GoogleFonts.hankenGrotesk(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  'Tidak ada jadwal mengajar pada tanggal ini. Silakan pilih tanggal yang memiliki jadwal mengajar.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.hankenGrotesk(
                    fontSize: 13.sp,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 20.h),
                ElevatedButton(
                  onPressed: () => context.pop(),
                  child: const Text('Kembali ke Kalender'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final cls = masterProvider.classes.firstWhere(
      (c) => c.id == schedule?.classId,
      orElse: () =>
          ClassModel(id: '', name: 'Kelas--', periodId: '', studentCount: 0),
    );

    final subject = masterProvider.subjects.firstWhere(
      (s) => s.id == schedule?.subjectId,
      orElse: () => SubjectModel(id: '', name: 'Mapel--', isActive: false),
    );

    final hr = masterProvider.hours.firstWhere(
      (h) => h.teachingHour == schedule?.teachingHour,
      orElse: () => HourModel(
        id: '',
        teachingHour: schedule?.teachingHour ?? 1,
        startTime: '00:00',
        endTime: '00:00',
      ),
    );

    // Kelompok jam pada hari yang sama (kelas + mapel sama) agar tampil rentang, mis. Jam Ke-9-11 (13:00 - 15:00)
    final nonNullSchedule = schedule;
    GroupedDailySchedule? currentGroup;
    try {
      currentGroup = availableGroupedSchedules.firstWhere(
        (g) => g.scheduleIds.contains(nonNullSchedule.id),
      );
    } catch (_) {
      currentGroup = null;
    }
    final groupTeachingHours =
        currentGroup?.teachingHours ?? [nonNullSchedule.teachingHour];
    final jamLabel = AppHelper.formatTeachingHours(groupTeachingHours);
    final matchedJamHours =
        masterProvider.hours
            .where((h) => groupTeachingHours.contains(h.teachingHour))
            .toList()
          ..sort((a, b) => a.teachingHour.compareTo(b.teachingHour));
    final hrStart = matchedJamHours.isNotEmpty
        ? matchedJamHours.first.startTime
        : hr.startTime;
    final hrEnd = matchedJamHours.isNotEmpty
        ? matchedJamHours.last.endTime
        : hr.endTime;

    final authProv = Provider.of<AuthProvider>(context, listen: false);
    final schoolTz = authProv.activeSchool?.timezone ?? 'WIB';
    final userTz = authProv.currentUser?.timezone;
    final isDifferentTz =
        userTz != null &&
        AppHelper.getTimezoneOffsetHours(userTz) !=
            AppHelper.getTimezoneOffsetHours(schoolTz);
    final schoolTzLabel = AppHelper.getTimezoneShortLabel(schoolTz);
    final jamTimeRange = AppHelper.formatScheduleTimeRange(
      hrStart: hrStart,
      hrEnd: hrEnd,
      schoolTz: schoolTz,
      userTz: userTz,
    );

    final isLoading = journalProvider.isLoading;
    final isBusy = isLoading || _isSaving;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing ? 'Revisi Jurnal Mengajar' : 'Isi Jurnal Mengajar',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20.w),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_existingJournal?.status == 'rejected') ...[
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      return Container(
                        padding: EdgeInsets.all(14.w),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.red.shade900.withValues(alpha: 0.25)
                              : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? Colors.red.shade800.withValues(alpha: 0.6)
                                : Colors.red.shade200,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: isDark
                                  ? Colors.red.shade300
                                  : Colors.red.shade700,
                              size: 22.sp,
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Jurnal Ditolak (Perlu Revisi)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.red.shade200
                                          : Colors.red.shade900,
                                      fontSize: 13.sp,
                                    ),
                                  ),
                                  if (_existingJournal?.rejectionNote != null &&
                                      _existingJournal!
                                          .rejectionNote!
                                          .isNotEmpty) ...[
                                    SizedBox(height: 4.h),
                                    Text(
                                      'Catatan Penolakan: ${_existingJournal!.rejectionNote}',
                                      style: TextStyle(
                                        color: isDark
                                            ? Colors.red.shade300
                                            : Colors.red.shade800,
                                        fontSize: 12.sp,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 16.h),
                ],
                // Info Summary Card (Read-only)
                Builder(
                  builder: (context) {
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    return Card(
                      color: isDark
                          ? Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest
                          : const Color(0xFFF1F5F9),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(16.w),
                        child: Column(
                          children: [
                            _buildSummaryRow(context, 'Kelas', cls.name),
                            const Divider(height: 16),
                            _buildSummaryRow(
                              context,
                              'Mata Pelajaran',
                              subject.name,
                            ),
                            const Divider(height: 16),
                            _buildSummaryRow(
                              context,
                              'Tanggal',
                              AppHelper.formatDate(
                                _existingJournal?.date ??
                                    (widget.dateStr != null
                                        ? DateTime.parse(widget.dateStr!)
                                        : (schedule?.date ?? DateTime.now())),
                              ),
                            ),
                            const Divider(height: 16),
                            _buildSummaryRow(
                              context,
                              'Jam Pelajaran',
                              'Jam Ke-$jamLabel ($jamTimeRange)',
                            ),
                            if (isDifferentTz && hrStart.isNotEmpty) ...[
                              const Divider(height: 16),
                              _buildSummaryRow(
                                context,
                                'Waktu Sekolah',
                                '$hrStart - $hrEnd $schoolTzLabel',
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
                SizedBox(height: 20.h),

                // Status Kehadiran Guru Selector
                Text(
                  'Status Kehadiran Guru',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 8.h),
                Row(
                  children: [
                    Expanded(
                      child: _buildAttendanceTypeOption(
                        context,
                        id: 'hadir',
                        label: 'Hadir',
                        subtitle: 'Mengajar',
                        icon: Icons.check_circle_outline_rounded,
                        color: const Color(0xFF10B981),
                        isSelected: _teacherAttendanceStatus == 'hadir',
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: _buildAttendanceTypeOption(
                        context,
                        id: 'izin',
                        label: 'Izin',
                        subtitle: 'Surat Izin',
                        icon: Icons.assignment_outlined,
                        color: const Color(0xFFF59E0B),
                        isSelected: _teacherAttendanceStatus == 'izin',
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: _buildAttendanceTypeOption(
                        context,
                        id: 'sakit',
                        label: 'Sakit',
                        subtitle: 'Surat Dokter',
                        icon: Icons.local_hospital_outlined,
                        color: const Color(0xFFEF4444),
                        isSelected: _teacherAttendanceStatus == 'sakit',
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16.h),

                // Absence notification banner & multi-schedule toggle
                if (_teacherAttendanceStatus != 'hadir') ...[
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final isSakit = _teacherAttendanceStatus == 'sakit';
                      final bgColor = isSakit
                          ? (isDark
                                ? Colors.red.shade900.withValues(alpha: 0.25)
                                : Colors.red.shade50)
                          : (isDark
                                ? Colors.amber.shade900.withValues(alpha: 0.25)
                                : Colors.amber.shade50);
                      final borderColor = isSakit
                          ? (isDark
                                ? Colors.red.shade800.withValues(alpha: 0.6)
                                : Colors.red.shade200)
                          : (isDark
                                ? Colors.amber.shade800.withValues(alpha: 0.6)
                                : Colors.amber.shade200);
                      final iconColor = isSakit
                          ? (isDark ? Colors.red.shade300 : Colors.red.shade700)
                          : (isDark
                                ? Colors.amber.shade300
                                : Colors.amber.shade800);
                      final titleColor = isSakit
                          ? (isDark ? Colors.red.shade200 : Colors.red.shade900)
                          : (isDark
                                ? Colors.amber.shade200
                                : Colors.amber.shade900);
                      final descColor = isSakit
                          ? (isDark ? Colors.red.shade300 : Colors.red.shade800)
                          : (isDark
                                ? Colors.amber.shade300
                                : Colors.amber.shade900);

                      return Container(
                        padding: EdgeInsets.all(14.w),
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              isSakit
                                  ? Icons.info_outline_rounded
                                  : Icons.mark_email_read_outlined,
                              color: iconColor,
                              size: 22.sp,
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isSakit
                                        ? 'Keterangan Sakit Guru'
                                        : 'Keterangan Izin Guru',
                                    style: GoogleFonts.hankenGrotesk(
                                      fontWeight: FontWeight.bold,
                                      color: titleColor,
                                      fontSize: 13.sp,
                                    ),
                                  ),
                                  SizedBox(height: 4.h),
                                  Text(
                                    isSakit
                                        ? 'Anda tidak perlu mengisi materi atau absensi siswa. Cukup unggah foto Surat Keterangan Dokter di bawah.'
                                        : 'Anda tidak perlu mengisi materi atau absensi siswa. Cukup unggah foto Surat Izin / Dispensasi di bawah.',
                                    style: GoogleFonts.hankenGrotesk(
                                      color: descColor,
                                      fontSize: 12.sp,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (availableGroupedSchedules.length > 1) ...[
                    SizedBox(height: 10.h),
                    Builder(
                      builder: (context) {
                        final isDark =
                            Theme.of(context).brightness == Brightness.dark;
                        return Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest
                                : const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF3B82F6)
                                  : const Color(0xFF93C5FD),
                            ),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              value: _applyToAllSchedulesToday,
                              onChanged: (val) {
                                setState(() {
                                  _applyToAllSchedulesToday = val ?? false;
                                });
                              },
                              activeColor: const Color(0xFF2563EB),
                              title: Text(
                                'Terapkan surat ini untuk semua jadwal hari ini (${availableGroupedSchedules.length} jadwal)',
                                style: GoogleFonts.hankenGrotesk(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF1E40AF),
                                ),
                              ),
                              subtitle: Text(
                                'Foto surat yang sama akan otomatis diterapkan ke semua jam mengajar Anda hari ini.',
                                style: GoogleFonts.hankenGrotesk(
                                  fontSize: 11.sp,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : const Color(0xFF3B82F6),
                                ),
                              ),
                              controlAffinity: ListTileControlAffinity.leading,
                              dense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8.w,
                                vertical: 2.h,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                  SizedBox(height: 16.h),
                ],

                // Normal Teaching Inputs (Only when hadir)
                if (_teacherAttendanceStatus == 'hadir') ...[
                  // Tujuan Pembelajaran (TP / CP / KD) - Opsional
                  Text(
                    'Tujuan Pembelajaran',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  TextFormField(
                    controller: _learningObjectiveController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      hintText:
                          'Opsional: Mis. Siswa mampu menganalisis konsep...',
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Materi Pembelajaran (Required) + Salin dari pertemuan lain
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Materi Pembelajaran',
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => _showCopyMaterialSheet(
                              context,
                              schedule?.subjectId ?? '',
                              schedule?.id ?? '',
                            ),
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10.w,
                                vertical: 4.h,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: isDark
                                  ? const Color(0xFF60A5FA)
                                  : const Color(0xFF2563EB),
                              backgroundColor: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFEFF6FF),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFDBEAFE),
                                width: 1,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8.r),
                              ),
                            ),
                            icon: Icon(Icons.content_copy_rounded, size: 14.sp),
                            label: Text(
                              'Salin Materi',
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  SizedBox(height: 8.h),
                  TextFormField(
                    controller: _materialController,
                    maxLines: 4,
                    validator: (value) {
                      if (_teacherAttendanceStatus == 'hadir' &&
                          (value == null || value.trim().isEmpty)) {
                        return 'Materi pembelajaran tidak boleh kosong';
                      }
                      return null;
                    },
                    decoration: const InputDecoration(
                      hintText:
                          'Jelaskan secara ringkas materi yang diajarkan hari ini...',
                    ),
                  ),
                  SizedBox(height: 20.h),

                  // Absensi Siswa
                  Text(
                    'Absensi Siswa',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  // Attendance Summary Header Card
                  Builder(
                    builder: (context) {
                      final totalStudents = masterProvider.students.length;
                      final totalHadir = masterProvider.students
                          .where(
                            (s) =>
                                _studentAttendance[s.id] == 'H' ||
                                _studentAttendance[s.id] == null,
                          )
                          .length;
                      final totalSakit = masterProvider.students
                          .where((s) => _studentAttendance[s.id] == 'S')
                          .length;
                      final totalIzin = masterProvider.students
                          .where((s) => _studentAttendance[s.id] == 'I')
                          .length;
                      final totalAlpa = masterProvider.students
                          .where((s) => _studentAttendance[s.id] == 'A')
                          .length;

                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;

                      return Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 8.h,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8.r),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _buildSummaryItem(
                              'Total',
                              '$totalStudents',
                              Theme.of(context).colorScheme.onSurface,
                            ),
                            _buildSummaryItem(
                              'Hadir',
                              '$totalHadir',
                              const Color(0xFF10B981),
                            ),
                            _buildSummaryItem(
                              'Sakit',
                              '$totalSakit',
                              const Color(0xFF2563EB),
                            ),
                            _buildSummaryItem(
                              'Izin',
                              '$totalIzin',
                              const Color(0xFFF59E0B),
                            ),
                            _buildSummaryItem('Alpa', '$totalAlpa', Colors.red),
                          ],
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 12.h),
                  // Student Search Field
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      return TextField(
                        controller: _studentSearchController,
                        onChanged: (value) {
                          setState(() {
                            _studentSearchQuery = value.trim().toLowerCase();
                          });
                        },
                        style: GoogleFonts.hankenGrotesk(fontSize: 12.5.sp),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Cari nama lengkap atau panggilan...',
                          hintStyle: GoogleFonts.hankenGrotesk(
                            fontSize: 12.sp,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.7),
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 19,
                          ),
                          suffixIcon: _studentSearchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.clear_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Hapus pencarian',
                                  onPressed: () {
                                    _studentSearchController.clear();
                                    setState(() {
                                      _studentSearchQuery = '';
                                    });
                                  },
                                )
                              : null,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14.w,
                            vertical: 12.h,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 12.h),
                  // Students List
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final allStudents = masterProvider.students;
                      final filteredStudents = _studentSearchQuery.isEmpty
                          ? allStudents
                          : allStudents.where((student) {
                              final name = student.name.toLowerCase();
                              final nickname = (student.nickname ?? '')
                                  .toLowerCase();
                              return name.contains(_studentSearchQuery) ||
                                  nickname.contains(_studentSearchQuery);
                            }).toList();
                      return Container(
                        constraints: BoxConstraints(maxHeight: 280.h),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Theme.of(context).colorScheme.surface
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: allStudents.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16.w),
                                  child: Text(
                                    'Tidak ada siswa terdaftar di kelas ini',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      fontSize: 13.sp,
                                    ),
                                  ),
                                ),
                              )
                            : filteredStudents.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16.w),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.search_off_rounded,
                                        size: 28.r,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                      SizedBox(height: 6.h),
                                      Text(
                                        'Siswa tidak ditemukan',
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurface,
                                          fontSize: 13.sp,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      SizedBox(height: 2.h),
                                      Text(
                                        'Coba nama lengkap atau nama panggilan lain.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                          fontSize: 11.5.sp,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                padding: EdgeInsets.all(10.w),
                                itemCount: filteredStudents.length,
                                separatorBuilder: (context, _) => Divider(
                                  height: 8,
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFF1F5F9),
                                ),
                                itemBuilder: (context, index) {
                                  final student = filteredStudents[index];
                                  final status =
                                      _studentAttendance[student.id] ?? 'H';

                                  return Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: 4.h,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                student.displayName,
                                                style:
                                                    GoogleFonts.hankenGrotesk(
                                                      fontSize: 12.5.sp,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.onSurface,
                                                    ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (student.nis != null &&
                                                  student.nis!.isNotEmpty)
                                                Text(
                                                  'NIS: ${student.nis}',
                                                  style:
                                                      GoogleFonts.hankenGrotesk(
                                                        fontSize: 10.sp,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        SizedBox(width: 8.w),
                                        // H, S, I, A Status Toggle Buttons
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildStatusToggle(
                                              context,
                                              'H',
                                              status == 'H',
                                              const Color(0xFF10B981),
                                              () {
                                                setState(() {
                                                  _studentAttendance[student
                                                          .id] =
                                                      'H';
                                                });
                                              },
                                            ),
                                            SizedBox(width: 4.w),
                                            _buildStatusToggle(
                                              context,
                                              'S',
                                              status == 'S',
                                              const Color(0xFF2563EB),
                                              () {
                                                setState(() {
                                                  _studentAttendance[student
                                                          .id] =
                                                      'S';
                                                });
                                              },
                                            ),
                                            SizedBox(width: 4.w),
                                            _buildStatusToggle(
                                              context,
                                              'I',
                                              status == 'I',
                                              const Color(0xFFF59E0B),
                                              () {
                                                setState(() {
                                                  _studentAttendance[student
                                                          .id] =
                                                      'I';
                                                });
                                              },
                                            ),
                                            SizedBox(width: 4.w),
                                            _buildStatusToggle(
                                              context,
                                              'A',
                                              status == 'A',
                                              Colors.red,
                                              () {
                                                setState(() {
                                                  _studentAttendance[student
                                                          .id] =
                                                      'A';
                                                });
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      );
                    },
                  ),
                  SizedBox(height: 24.h),
                ],

                // Catatan
                Text(
                  _teacherAttendanceStatus == 'hadir'
                      ? 'Catatan Pembelajaran'
                      : 'Keterangan Tambahan (Opsional)',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 8.h),
                TextFormField(
                  controller: _noteController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: _teacherAttendanceStatus == 'hadir'
                        ? 'Catatan tambahan seperti siswa yang tidak kondusif, kendala sarana, dll (Opsional)...'
                        : 'Tuliskan alasan sakit / izin atau catatan untuk admin/kepala sekolah...',
                  ),
                ),
                SizedBox(height: 20.h),

                // Lampiran Jurnal / Lampiran Surat
                Row(
                  children: [
                    Text(
                      _teacherAttendanceStatus == 'hadir'
                          ? 'Lampiran Foto Kegiatan'
                          : 'Foto Surat Keterangan / Izin',
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      ' (Wajib min. 1)',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4.h),
                Text(
                  _teacherAttendanceStatus == 'hadir'
                      ? 'Tambahkan foto bukti kegiatan mengajar (1 - 3 foto)'
                      : 'Lampirkan foto surat dokter / surat izin resmi (1 - 3 foto)',
                  style: TextStyle(
                    fontSize: 11.sp,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 10.h),
                Builder(
                  builder: (context) {
                    final totalSlots =
                        _existingImageUrls.length + _imageBytesList.length;
                    final canAdd = totalSlots < _maxImages;
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;

                    return Wrap(
                      spacing: 10.w,
                      runSpacing: 10.h,
                      children: [
                        // Existing photos (from edit mode)
                        for (int i = 0; i < _existingImageUrls.length; i++)
                          _buildPhotoTile(
                            child: _existingImageUrls[i].startsWith('http')
                                ? Image.network(
                                    _existingImageUrls[i],
                                    fit: BoxFit.cover,
                                    errorBuilder: (ctx, err, st) => const Icon(
                                      Icons.broken_image,
                                      color: Colors.grey,
                                    ),
                                  )
                                : const Icon(Icons.image, color: Colors.grey),
                            onDelete: () =>
                                setState(() => _existingImageUrls.removeAt(i)),
                          ),
                        // New photos
                        for (int i = 0; i < _imageBytesList.length; i++)
                          _buildPhotoTile(
                            child: Image.memory(
                              _imageBytesList[i],
                              fit: BoxFit.cover,
                            ),
                            onDelete: () => setState(() {
                              _imageBytesList.removeAt(i);
                              _imageNamesList.removeAt(i);
                            }),
                          ),
                        // Add button slot
                        if (canAdd)
                          InkWell(
                            onTap: _showImageSourceDialog,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 80.w,
                              height: 80.w,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.surfaceContainerHighest
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1),
                                  style: BorderStyle.solid,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _teacherAttendanceStatus == 'hadir'
                                        ? Icons.add_a_photo_outlined
                                        : Icons.upload_file_outlined,
                                    size: 22.r,
                                    color: const Color(0xFF2563EB),
                                  ),
                                  SizedBox(height: 4.h),
                                  Text(
                                    _teacherAttendanceStatus == 'hadir'
                                        ? 'Tambah\nFoto'
                                        : 'Unggah\nSurat',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 9.sp,
                                      color: const Color(0xFF2563EB),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                SizedBox(height: 40.h),

                // Submit Button
                ElevatedButton(
                  onPressed: isBusy ? null : () => _submitForm(schedule!),
                  style: _teacherAttendanceStatus != 'hadir'
                      ? ElevatedButton.styleFrom(
                          backgroundColor: _teacherAttendanceStatus == 'sakit'
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFF59E0B),
                          foregroundColor: Colors.white,
                        )
                      : null,
                  child: isBusy
                      ? SizedBox(
                          height: 24.w,
                          width: 24.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          _isEditing
                              ? 'Kirim Revisi Jurnal'
                              : (_teacherAttendanceStatus == 'sakit'
                                    ? 'Kirim Surat Keterangan Sakit'
                                    : (_teacherAttendanceStatus == 'izin'
                                          ? 'Kirim Surat Izin'
                                          : 'Simpan')),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAttendanceTypeOption(
    BuildContext context, {
    required String id,
    required String label,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool isSelected,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: () {
        setState(() {
          _teacherAttendanceStatus = id;
        });
      },
      borderRadius: BorderRadius.circular(12.r),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 8.w),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: isDark ? 0.25 : 0.12)
              : (isDark ? Theme.of(context).colorScheme.surface : Colors.white),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: isSelected
                ? color
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.15),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? color
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              size: 22.sp,
            ),
            SizedBox(height: 6.h),
            Text(
              label,
              style: GoogleFonts.hankenGrotesk(
                fontSize: 13.sp,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected
                    ? color
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: GoogleFonts.hankenGrotesk(
                fontSize: 10.sp,
                color: isSelected
                    ? color.withValues(alpha: 0.9)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(BuildContext context, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 10.sp,
            fontWeight: FontWeight.w600,
            color: color.withValues(alpha: 0.8),
          ),
        ),
        SizedBox(height: 2.h),
        Text(
          value,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusToggle(
    BuildContext context,
    String label,
    bool isSelected,
    Color activeColor,
    VoidCallback onTap,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 28.w,
        height: 28.w,
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor
              : (isDark ? Theme.of(context).colorScheme.surface : Colors.white),
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected
                ? activeColor
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 11.sp,
            fontWeight: FontWeight.w800,
            color: isSelected
                ? Colors.white
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
        ),
      ),
    );
  }

  void _showCopyMaterialSheet(
    BuildContext context,
    String currentSubjectId,
    String currentScheduleId,
  ) {
    final journalProvider = context.read<JournalProvider>();
    final masterProvider = context.read<MasterDataProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Prioritize same subject first, deduplicate by (subjectId, learningObjective, material)
    final seenKeys = <String>{};
    final candidates = <JournalModel>[];

    final sorted = [...journalProvider.teacherJournals]
      ..sort((a, b) => b.date.compareTo(a.date));

    for (final pass in [0, 1]) {
      for (final j in sorted) {
        if (j.scheduleId == currentScheduleId) continue;
        final mat = j.material.trim();
        if (mat.isEmpty) continue;
        if (pass == 0 && j.subjectId != currentSubjectId) continue;
        if (pass == 1 && j.subjectId == currentSubjectId) continue;

        final tp = j.learningObjective?.trim() ?? '';
        final dedupKey = '${j.subjectId}|$tp|$mat';
        if (seenKeys.add(dedupKey)) {
          candidates.add(j);
          if (candidates.length >= 15) break;
        }
      }
      if (candidates.length >= 15) break;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 10.h),
                  child: Container(
                    width: 38.w,
                    height: 4.h,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2.r),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 20.w,
                    vertical: 6.h,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.content_copy_rounded,
                        color: Color(0xFF2563EB),
                        size: 20,
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Text(
                          'Salin Materi Pertemuan Lain',
                          style: GoogleFonts.hankenGrotesk(
                            fontSize: 15.5.sp,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (candidates.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: 28.h,
                      horizontal: 20.w,
                    ),
                    child: Text(
                      'Belum ada riwayat materi jurnal yang dapat disalin.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 13.sp,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.all(16.w),
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) => SizedBox(height: 8.h),
                      itemBuilder: (_, index) {
                        final j = candidates[index];
                        final cls = masterProvider.classes.firstWhere(
                          (c) => c.id == j.classId,
                          orElse: () => ClassModel(
                            id: '',
                            name: 'Kelas',
                            periodId: '',
                            studentCount: 0,
                          ),
                        );
                        final subj = masterProvider.subjects.firstWhere(
                          (s) => s.id == j.subjectId,
                          orElse: () => SubjectModel(
                            id: '',
                            name: 'Mapel',
                            isActive: false,
                          ),
                        );
                        final isSameSubject = j.subjectId == currentSubjectId;

                        return InkWell(
                          onTap: () {
                            setState(() {
                              _materialController.text = j.material;
                              if (j.learningObjective != null &&
                                  j.learningObjective!.trim().isNotEmpty) {
                                _learningObjectiveController.text =
                                    j.learningObjective!;
                              }
                            });
                            Navigator.pop(ctx);
                            AppHelper.showSnackBar(
                              context,
                              'Materi${j.learningObjective?.trim().isNotEmpty == true ? ' & TP' : ''} berhasil disalin.',
                            );
                          },
                          borderRadius: BorderRadius.circular(12.r),
                          child: Container(
                            padding: EdgeInsets.all(12.w),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12.r),
                              border: Border.all(
                                color: isSameSubject
                                    ? const Color(0xFF93C5FD)
                                    : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${subj.name} • ${cls.name}',
                                        style: GoogleFonts.hankenGrotesk(
                                          fontSize: 12.sp,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF2563EB),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      DateFormat(
                                        'd MMM',
                                        'id_ID',
                                      ).format(j.date),
                                      style: GoogleFonts.hankenGrotesk(
                                        fontSize: 11.sp,
                                        color: const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                                if (j.learningObjective != null &&
                                    j.learningObjective!.trim().isNotEmpty) ...[
                                  SizedBox(height: 4.h),
                                  Text(
                                    'TP: ${j.learningObjective!.trim()}',
                                    style: GoogleFonts.hankenGrotesk(
                                      fontSize: 11.5.sp,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF334155),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                SizedBox(height: 4.h),
                                Text(
                                  j.material,
                                  style: GoogleFonts.hankenGrotesk(
                                    fontSize: 12.5.sp,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
