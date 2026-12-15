import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../../providers/master_data_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/schedule_provider.dart';
import '../../../models/teacher_model.dart';
import '../../../models/school_model.dart';
import '../../../widgets/admin_drawer.dart';
import '../../../widgets/admin_selection_action_button.dart';
import '../../../widgets/admin_search_filter_bar.dart';
import '../../../widgets/state_widgets.dart';
import '../../../core/utils/helper.dart';
import '../../../core/utils/image_crop_helper.dart';
import '../../../repositories/supabase_auth_repository.dart';
import '../../../services/excel_export_service.dart';
import '../../../widgets/export_preview_screen.dart';
import '../../../widgets/app_dialog_actions.dart';
import '../../../widgets/app_scaffold.dart';

class MasterTeacherScreen extends StatefulWidget {
  const MasterTeacherScreen({super.key});

  @override
  State<MasterTeacherScreen> createState() => _MasterTeacherScreenState();
}

class _MasterTeacherScreenState extends State<MasterTeacherScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedPosition = 'all';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshData();
    });
    _searchController.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    setState(() {
      _searchQuery = _searchController.text.toLowerCase();
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSelectionMode({String? initialId}) {
    setState(() {
      _isSelectionMode = !_isSelectionMode;
      _selectedIds.clear();
      if (_isSelectionMode && initialId != null) {
        _selectedIds.add(initialId);
      }
    });
  }

  void _toggleSelectItem(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll(List<TeacherModel> allTeachers) {
    setState(() {
      if (_selectedIds.length == allTeachers.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.addAll(allTeachers.map((t) => t.id));
      }
    });
  }

  Future<void> _handleBatchDeactivate() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Nonaktifkan $count Guru',
          style: TextStyle(color: Colors.orange.shade800),
        ),
        content: Text(
          'Apakah Anda yakin ingin menonaktifkan $count guru yang dipilih '
          'dari sekolah ini? Guru tidak akan bisa mengisi atau mengubah jurnal '
          'di sekolah ini, tetapi akun, akses baca, dan seluruh riwayat datanya '
          'tetap tersimpan.',
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Nonaktifkan',
            isDestructive: true,
            confirmButtonColor: Colors.orange.shade800,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );
      final idsToDeactivate = _selectedIds.toList();
      final success = await masterProvider.deleteMultipleTeachers(
        idsToDeactivate,
      );
      if (!mounted) return;
      if (success) {
        AppHelper.showSnackBar(
          context,
          '$count guru berhasil dinonaktifkan dari sekolah ini. '
          'Riwayat data tetap tersimpan.',
        );
        setState(() {
          _selectedIds.clear();
          _isSelectionMode = false;
        });
      } else {
        AppHelper.showSnackBar(
          context,
          masterProvider.errorMessage ?? 'Gagal menonaktifkan data guru.',
          isError: true,
        );
      }
    }
  }

  bool _isExporting = false;

  Future<void> _handleExportExcel(
    List<TeacherModel> teachers,
    AuthProvider auth,
  ) async {
    if (_isExporting) return;
    if (teachers.isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Tidak ada data guru untuk diekspor.',
        isError: true,
      );
      return;
    }

    setState(() => _isExporting = true);
    AppHelper.showSnackBar(context, 'Mempersiapkan file Excel...');

    try {
      final schoolName = auth.activeSchoolName.isNotEmpty
          ? auth.activeSchoolName
          : 'Sekolah';
      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );
      final scheduleProvider = Provider.of<ScheduleProvider>(
        context,
        listen: false,
      );

      // Ensure schedules for active school are loaded
      if (scheduleProvider.schedules.isEmpty && auth.activeSchoolId != null) {
        await scheduleProvider.loadAllSchedules(auth.activeSchoolId);
      }

      if (!mounted) return;
      const headers = ['No', 'Nama Guru', 'Jabatan', 'Email', 'No. HP'];
      final rows = teachers.asMap().entries.map((e) {
        final t = e.value;
        return [
          '${e.key + 1}',
          t.name,
          t.position,
          t.email,
          t.phoneNumber,
        ];
      }).toList();

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ExcelExportPreviewScreen(
            title: 'Preview Ekspor Data Guru',
            subtitle: 'Data Guru • $schoolName',
            headers: headers,
            rows: rows,
            onDownload: () => ExcelExportService.exportTeachers(
              teachers: teachers,
              schoolName: schoolName,
              schedules: scheduleProvider.schedules,
              masterProvider: masterProvider,
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Ekspor gagal. Silakan coba lagi.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _refreshData() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await Provider.of<MasterDataProvider>(
      context,
      listen: false,
    ).loadAllData(authProvider.activeSchoolId);
  }

  void _showFormDialog({TeacherModel? teacher}) {
    if (teacher == null) {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );

      SchoolModel? school = authProvider.activeSchool;
      if (school == null && authProvider.activeSchoolId != null) {
        try {
          final m = authProvider.userMemberships.firstWhere(
            (m) => m.schoolId == authProvider.activeSchoolId,
          );
          school = SchoolModel(
            id: m.schoolId,
            name: m.schoolName,
            logoUrl: m.logoUrl,
          );
        } catch (_) {}
      }

      if (school != null) {
        final plan = school.plan.toUpperCase();
        final maxLimit = school.maxTeachers > 0
            ? school.maxTeachers
            : (school.isEnterprise
                  ? 999
                  : (school.isUltra ? 150 : (school.isPro ? 50 : 30)));
        if (masterProvider.teachers.where((t) => !t.isDeleted).length >=
            maxLimit) {
          AppHelper.showSnackBar(
            context,
            'Batas kuota $maxLimit guru untuk paket $plan telah tercapai. Tingkatkan paket di Pengaturan untuk menambah lebih banyak guru.',
            isError: true,
          );
          return;
        }
      }
    }

    final nameController = TextEditingController(text: teacher?.name ?? '');
    final posController = TextEditingController(text: teacher?.position ?? '');
    final phoneController = TextEditingController(
      text: teacher?.phoneNumber ?? '',
    );
    final emailController = TextEditingController(text: teacher?.email ?? '');
    final addressController = TextEditingController(
      text: teacher?.address ?? '',
    );
    Uint8List? tempImageBytes;
    String? tempImageName;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickDialogImage({
            ImageSource source = ImageSource.gallery,
          }) async {
            final result = await pickAndCropImage(
              context: context,
              source: source,
            );
            if (result != null) {
              setDialogState(() {
                tempImageBytes = result.bytes;
                tempImageName = result.name;
              });
            }
          }

          Future<void> showImageSourceSheet() async {
            await showModalBottomSheet<void>(
              context: context,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
              ),
              builder: (sheetCtx) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 8.h),
                    Container(
                      width: 40.w,
                      height: 4.h,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2.r),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.photo_library),
                      title: const Text('Pilih dari Galeri'),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickDialogImage(source: ImageSource.gallery);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.camera_alt),
                      title: const Text('Ambil dari Kamera'),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickDialogImage(source: ImageSource.camera);
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              top: 20.h,
              left: 20.w,
              right: 20.w,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    teacher == null ? 'Tambah Guru Baru' : 'Edit Data Guru',
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16.h),

                  // Teacher Photo selection
                  Center(
                    child: Stack(
                      children: [
                        CircleAvatar(
                          radius: 44.r,
                          backgroundColor: Colors.grey[200],
                          backgroundImage: tempImageBytes != null
                              ? MemoryImage(tempImageBytes!)
                              : ((teacher?.photoUrl?.startsWith('http') ??
                                            false)
                                        ? CachedNetworkImageProvider(
                                            teacher!.photoUrl!,
                                          )
                                        : null)
                                    as ImageProvider?,
                          onBackgroundImageError: (exception, stackTrace) {
                            debugPrint(
                              'Error loading dialog teacher avatar: $exception',
                            );
                          },
                          child:
                              tempImageBytes == null &&
                                  !(teacher?.photoUrl?.startsWith('http') ??
                                      false)
                              ? Icon(
                                  Icons.person,
                                  size: 44.r,
                                  color: Colors.grey[400],
                                )
                              : null,
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: showImageSourceSheet,
                              child: Container(
                                padding: EdgeInsets.all(6.w),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF2563EB),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.camera_alt,
                                  size: 14.r,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16.h),

                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Nama Lengkap',
                      hintText: 'Nama lengkap beserta gelar',
                    ),
                  ),
                  SizedBox(height: 12.h),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        final masterProvider = Provider.of<MasterDataProvider>(
                          context,
                          listen: false,
                        );
                        final subjectNames = masterProvider.subjects
                            .map((s) => s.name)
                            .toList();
                        _showPositionSelector(
                          context,
                          subjectNames,
                          posController.text,
                          (selected) {
                            setDialogState(() {
                              posController.text = selected;
                            });
                          },
                        );
                      },
                      child: AbsorbPointer(
                        child: TextField(
                          controller: posController,
                          decoration: const InputDecoration(
                            labelText: 'Jabatan',
                            hintText:
                                'Ketuk untuk memilih jabatan / guru mapel...',
                            suffixIcon: Icon(Icons.arrow_drop_down),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 12.h),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor Telepon',
                      hintText: 'Contoh: 08123456789',
                    ),
                  ),
                  SizedBox(height: 12.h),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    enabled: teacher == null,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      hintText: 'Contoh: guru@jurnal.com',
                      helperText:
                          'Email ini digunakan guru untuk masuk. Guru membuat password saat mendaftar.',
                    ),
                  ),
                  SizedBox(height: 12.h),
                  TextField(
                    controller: addressController,
                    decoration: const InputDecoration(
                      labelText: 'Alamat',
                      hintText: 'Alamat lengkap rumah',
                    ),
                  ),
                  AppDialogActions(
                    padding: EdgeInsets.only(top: 8.h, bottom: 20.h),
                    cancelText: 'Batal',
                    confirmText: 'Simpan',
                    isLoading: isSaving,
                    onCancel: isSaving ? null : () => Navigator.pop(context),
                    onConfirm: isSaving
                        ? null
                        : () async {
                            if (nameController.text.trim().isEmpty) {
                              AppHelper.showSnackBar(
                                context,
                                'Nama guru tidak boleh kosong',
                                isError: true,
                              );
                              return;
                            }
                            if (posController.text.trim().isEmpty) {
                              AppHelper.showSnackBar(
                                context,
                                'Jabatan/guru mapel tidak boleh kosong',
                                isError: true,
                              );
                              return;
                            }
                            if (emailController.text.trim().isEmpty) {
                              AppHelper.showSnackBar(
                                context,
                                'Email tidak boleh kosong',
                                isError: true,
                              );
                              return;
                            }

                            setDialogState(() {
                              isSaving = true;
                            });

                            final authProvider = Provider.of<AuthProvider>(
                              context,
                              listen: false,
                            );
                            final masterProvider =
                                Provider.of<MasterDataProvider>(
                                  context,
                                  listen: false,
                                );

                            String? uploadedPhotoUrl = teacher?.photoUrl;
                            if (tempImageBytes != null &&
                                tempImageName != null &&
                                authProvider.authRepository
                                    is SupabaseAuthRepository) {
                              try {
                                final supabaseRepo =
                                    authProvider.authRepository
                                        as SupabaseAuthRepository;
                                final targetId =
                                    teacher?.id ?? const Uuid().v4();
                                uploadedPhotoUrl = await supabaseRepo
                                    .uploadProfilePhoto(
                                      tempImageBytes!,
                                      tempImageName!,
                                      targetId,
                                    );
                              } catch (e) {
                                if (context.mounted) {
                                  AppHelper.showSnackBar(
                                    context,
                                    'Gagal upload foto: $e',
                                    isError: true,
                                  );
                                }
                                setDialogState(() {
                                  isSaving = false;
                                });
                                return;
                              }
                            }

                            bool success;
                            if (teacher == null) {
                              success = await masterProvider.createTeacher(
                                TeacherModel(
                                  id: '',
                                  name: nameController.text.trim(),
                                  position: posController.text.trim(),
                                  phoneNumber: phoneController.text.trim(),
                                  email: emailController.text.trim(),
                                  address: addressController.text.trim(),
                                  photoUrl: uploadedPhotoUrl,
                                ),
                              );
                            } else {
                              success = await masterProvider.updateTeacher(
                                teacher.copyWith(
                                  name: nameController.text.trim(),
                                  position: posController.text.trim(),
                                  phoneNumber: phoneController.text.trim(),
                                  address: addressController.text.trim(),
                                  photoUrl: uploadedPhotoUrl,
                                ),
                              );
                            }

                            if (success && context.mounted) {
                              AppHelper.showSnackBar(
                                context,
                                'Data guru berhasil disimpan!',
                              );
                              Navigator.pop(context);
                            } else if (context.mounted) {
                              AppHelper.showSnackBar(
                                context,
                                masterProvider.errorMessage ??
                                    'Gagal menyimpan data guru.',
                                isError: true,
                              );
                            }

                            setDialogState(() {
                              isSaving = false;
                            });
                          },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleDeactivate(String id) async {
    final masterProvider = Provider.of<MasterDataProvider>(
      context,
      listen: false,
    );
    final success = await masterProvider.deleteTeacher(id);
    if (success && mounted) {
      AppHelper.showSnackBar(
        context,
        'Guru berhasil dinonaktifkan dari sekolah ini. '
        'Riwayat data tetap tersimpan.',
      );
    } else if (mounted) {
      AppHelper.showSnackBar(
        context,
        masterProvider.errorMessage ?? 'Gagal menonaktifkan data guru.',
        isError: true,
      );
    }
  }

  Future<void> _launchWhatsApp(String phone) async {
    if (phone.trim().isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Nomor WhatsApp belum terdaftar',
        isError: true,
      );
      return;
    }

    String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '62${cleanPhone.substring(1)}';
    }

    final url = Uri.parse('https://wa.me/$cleanPhone');
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        AppHelper.showSnackBar(
          context,
          'Tidak dapat membuka WhatsApp',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal membuka link WhatsApp',
          isError: true,
        );
      }
    }
  }

  /// Group teachers by position, applying search and position filter.
  Map<String, List<TeacherModel>> _buildGroups(List<TeacherModel> teachers) {
    final filtered = teachers.where((t) {
      final pos = t.position.trim().isEmpty ? 'Lainnya' : t.position.trim();
      final matchesPosition =
          _selectedPosition == 'all' || pos == _selectedPosition;
      if (!matchesPosition) return false;

      if (_searchQuery.isEmpty) return true;
      return t.name.toLowerCase().contains(_searchQuery) ||
          t.position.toLowerCase().contains(_searchQuery) ||
          t.email.toLowerCase().contains(_searchQuery);
    }).toList();

    final Map<String, List<TeacherModel>> groups = {};
    for (final t in filtered) {
      final key = t.position.trim().isEmpty ? 'Lainnya' : t.position.trim();
      groups.putIfAbsent(key, () => []).add(t);
    }

    // Sort keys alphabetically, but put 'Lainnya' at the end
    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        if (a == 'Lainnya') return 1;
        if (b == 'Lainnya') return -1;
        return a.compareTo(b);
      });

    return {for (final k in sortedKeys) k: groups[k]!};
  }

  Widget _buildTeacherCard(TeacherModel t) {
    return Dismissible(
      key: Key(t.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: EdgeInsets.only(right: 20.w),
        decoration: BoxDecoration(
          color: Colors.orange.shade700,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.person_off_rounded, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Nonaktifkan Guru'),
            content: const Text(
              'Nonaktifkan guru ini dari sekolah ini? '
              'Guru tidak akan bisa mengisi atau mengubah jurnal di sekolah '
              'ini, tetapi akun, akses baca, dan seluruh riwayat datanya tetap '
              'tersimpan.',
            ),
            actionsPadding: EdgeInsets.zero,
            actions: [
              AppDialogActions(
                cancelText: 'Batal',
                confirmText: 'Nonaktifkan',
                isDestructive: true,
                confirmButtonColor: Colors.orange.shade800,
                onCancel: () => Navigator.pop(context, false),
                onConfirm: () => Navigator.pop(context, true),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          // The provider reloads the roster after deactivation, so let the
          // card snap back instead of leaving a dismissed widget in the tree.
          _handleDeactivate(t.id);
        }
        return false;
      },
      child: Builder(
        builder: (context) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return InkWell(
              onTap: _isSelectionMode
                  ? () => _toggleSelectItem(t.id)
                  : () => context.push('/admin/master-data/teachers/${t.id}'),
              onLongPress: () {
                if (!_isSelectionMode) {
                  _toggleSelectionMode(initialId: t.id);
                } else {
                  _toggleSelectItem(t.id);
                }
              },
              child: Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: _selectedIds.contains(t.id)
                    ? (isDark
                          ? const Color(0xFF1E3A8A).withValues(alpha: 0.35)
                          : const Color(0xFFEFF6FF))
                    : (isDark
                          ? Theme.of(context).colorScheme.surface
                          : Colors.white),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: _selectedIds.contains(t.id)
                        ? const Color(0xFF2563EB)
                        : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                    width: _selectedIds.contains(t.id) ? 1.5 : 1.0,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 8.h,
                  ),
                  child: Row(
                    children: [
                      if (_isSelectionMode) ...[
                        Checkbox(
                          value: _selectedIds.contains(t.id),
                          activeColor: const Color(0xFF2563EB),
                          onChanged: (_) => _toggleSelectItem(t.id),
                        ),
                        SizedBox(width: 4.w),
                      ],
                      CircleAvatar(
                        key: ValueKey('teacher_avatar_${t.id}_${t.photoUrl}'),
                        radius: 20.r,
                        backgroundColor: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFF1F5F9),
                        backgroundImage:
                            t.photoUrl != null && t.photoUrl!.startsWith('http')
                            ? CachedNetworkImageProvider(t.photoUrl!)
                            : null,
                        onBackgroundImageError: (exception, stackTrace) {
                          debugPrint(
                            'Error loading teacher avatar for ${t.id}: $exception',
                          );
                        },
                        child:
                            t.photoUrl == null ||
                                !t.photoUrl!.startsWith('http')
                            ? Icon(
                                Icons.person,
                                size: 20.r,
                                color: Colors.grey[400],
                              )
                            : null,
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.name,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 2.h),
                            Text(
                              t.position,
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (t.phoneNumber.isNotEmpty) ...[
                              SizedBox(height: 2.h),
                              Text(
                                'Telp: ${t.phoneNumber}',
                                style: TextStyle(
                                  fontSize: 11.sp,
                                  color: Theme.of(context).colorScheme.outline,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      SizedBox(width: 8.w),
                      if (!_isSelectionMode)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                Icons.chat,
                                color: t.phoneNumber.trim().isEmpty
                                    ? Colors.grey[400]
                                    : const Color(0xFF25D366),
                                size: 20.sp,
                              ),
                              tooltip: 'WhatsApp',
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.all(2.w),
                              onPressed: () => _launchWhatsApp(t.phoneNumber),
                            ),
                            SizedBox(width: 2.w),
                            IconButton(
                              icon: Icon(
                                Icons.edit_outlined,
                                color: Colors.indigo,
                                size: 20.sp,
                              ),
                              tooltip: 'Edit Guru',
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.all(2.w),
                              onPressed: () => _showFormDialog(teacher: t),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    );
  }

  Widget _buildGroupHeader(String title, int count) {
    return Padding(
      padding: EdgeInsets.only(top: 8.h, bottom: 8.h),
      child: Row(
        children: [
          Container(
            width: 4.w,
            height: 18.h,
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF2563EB),
                letterSpacing: 0.3,
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '$count guru',
              style: TextStyle(
                fontSize: 11.sp,
                color: const Color(0xFF2563EB),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final masterProvider = context.watch<MasterDataProvider>();
    final teachers = masterProvider.teachers
        .where((t) => !t.isDeleted)
        .toList();
    final positions =
        teachers
            .map(
              (t) => t.position.trim().isEmpty ? 'Lainnya' : t.position.trim(),
            )
            .toSet()
            .toList()
          ..sort();
    final filterItems = [
      AdminFilterItem(id: 'all', label: 'Semua', count: teachers.length),
      ...positions.map((pos) {
        final cnt = teachers
            .where(
              (t) =>
                  (t.position.trim().isEmpty ? 'Lainnya' : t.position.trim()) ==
                  pos,
            )
            .length;
        return AdminFilterItem(id: pos, label: pos, count: cnt);
      }),
    ];

    final groups = _buildGroups(teachers);
    final visibleTeachers = groups.values.expand((element) => element).toList();
    final hasResults = groups.isNotEmpty;

    // Build a flat list of items: [header, card, card, ..., header, card, ...]
    final List<Widget> listItems = [];
    groups.forEach((category, categoryTeachers) {
      listItems.add(_buildGroupHeader(category, categoryTeachers.length));
      for (final t in categoryTeachers) {
        listItems.add(
          Padding(
            padding: EdgeInsets.only(bottom: 10.h),
            child: _buildTeacherCard(t),
          ),
        );
      }
      listItems.add(SizedBox(height: 4.h));
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        context.go('/admin/dashboard');
      },
      child: AppScaffold(
        appBar: _isSelectionMode
            ? AppBar(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  }),
                ),
                title: Text(
                  '${_selectedIds.length} Terpilih',
                  style: const TextStyle(color: Colors.white),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(
                      Icons.checklist_rounded,
                      color: Colors.white,
                    ),
                    tooltip: _selectedIds.length == visibleTeachers.length
                        ? 'Batal Pilih Semua'
                        : 'Pilih Semua',
                    onPressed: () => _selectAll(visibleTeachers),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.person_off_rounded,
                      color: Colors.orangeAccent,
                    ),
                    tooltip: 'Nonaktifkan Massal',
                    onPressed: _selectedIds.isEmpty
                        ? null
                        : _handleBatchDeactivate,
                  ),
                ],
              )
            : AppBar(
                leading: AppMenuButton(
                  child: Builder(
                    builder: (ctx) => IconButton(
                      icon: const Icon(Icons.menu_rounded),
                      tooltip: 'Menu',
                      onPressed: () => Scaffold.of(ctx).openDrawer(),
                    ),
                  ),
                ),
                title: const Text('Data Guru'),
                actions: [
                  IconButton(
                    icon: _isExporting
                        ? SizedBox(
                            width: 18.w,
                            height: 18.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF2563EB),
                            ),
                          )
                        : const Icon(
                            Icons.table_view_rounded,
                            color: Color(0xFF10B981),
                          ),
                    tooltip: 'Ekspor Excel',
                    onPressed: (_isExporting || visibleTeachers.isEmpty)
                        ? null
                        : () {
                            final authProvider = Provider.of<AuthProvider>(
                              context,
                              listen: false,
                            );
                            _handleExportExcel(visibleTeachers, authProvider);
                          },
                  ),
                  AdminSelectionActionButton(
                    onPressed: visibleTeachers.isEmpty
                        ? null
                        : () => _toggleSelectionMode(),
                  ),
                ],
              ),
        drawer: const AdminDrawer(currentRoute: '/admin/master-data/teachers'),
        body: Column(
          children: [
            AdminSearchFilterBar(
              searchController: _searchController,
              searchHint: 'Cari nama guru, jabatan, atau email...',
              searchQuery: _searchQuery,
              onSearchChanged: (val) {
                setState(() {
                  _searchQuery = val.toLowerCase();
                });
              },
              onSearchCleared: () {
                setState(() {
                  _searchController.clear();
                  _searchQuery = '';
                });
              },
              filterItems: filterItems,
              selectedFilterId: _selectedPosition,
              onFilterSelected: (id) {
                setState(() {
                  _selectedPosition = id;
                });
              },
            ),
            SizedBox(height: 12.h),

            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshData,
                color: const Color(0xFF2563EB),
                child: masterProvider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : teachers.isEmpty
                    ? const AppEmptyWidget(
                        title: 'Guru Kosong',
                        subtitle:
                            'Tekan tombol + di bawah untuk menambah data guru.',
                      )
                    : !hasResults
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.all(32.w),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.search_off,
                                size: 48.r,
                                color: Colors.grey[300],
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                'Tidak ada guru yang cocok',
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: Colors.grey[500],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 4.h),
                              Text(
                                _searchQuery.isNotEmpty
                                    ? '"$_searchQuery"'
                                    : 'Dengan filter jabatan: $_selectedPosition',
                                style: TextStyle(
                                  fontSize: 13.sp,
                                  color: Colors.grey[400],
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 100.h),
                        children: listItems,
                      ),
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _showFormDialog(),
          backgroundColor: const Color(0xFF2563EB),
          foregroundColor: Colors.white,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }

  void _showPositionSelector(
    BuildContext context,
    List<String> subjects,
    String currentPosition,
    Function(String) onSelect,
  ) {
    final searchController = TextEditingController();
    List<String> options = subjects.map((s) => 'Guru $s').toSet().toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final query = searchController.text.toLowerCase();
          final filteredOptions = options
              .where((opt) => opt.toLowerCase().contains(query))
              .toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              top: 20.h,
              left: 20.w,
              right: 20.w,
            ),
            child: SizedBox(
              height: 400.h,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pilih Jabatan / Guru Mapel',
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 12.h),
                  TextField(
                    controller: searchController,
                    decoration: const InputDecoration(
                      hintText: 'Cari mata pelajaran / jabatan...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  SizedBox(height: 12.h),
                  Expanded(
                    child: filteredOptions.isEmpty
                        ? const Center(
                            child: Text('Tidak ada pilihan ditemukan'),
                          )
                        : ListView.builder(
                            itemCount: filteredOptions.length,
                            itemBuilder: (context, index) {
                              final opt = filteredOptions[index];
                              final isSelected =
                                  opt.toLowerCase() ==
                                  currentPosition.toLowerCase();
                              return ListTile(
                                title: Text(
                                  opt,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? const Color(0xFF2563EB)
                                        : null,
                                  ),
                                ),
                                trailing: isSelected
                                    ? const Icon(
                                        Icons.check,
                                        color: Color(0xFF2563EB),
                                      )
                                    : null,
                                onTap: () {
                                  onSelect(opt);
                                  Navigator.pop(context);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
