import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../providers/master_data_provider.dart';
import '../../../models/student_model.dart';
import '../../../models/class_model.dart';
import '../../../widgets/state_widgets.dart';
import '../../../widgets/admin_search_filter_bar.dart';
import '../../../core/utils/helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/animated_widgets.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/excel_export_service.dart';
import '../../../widgets/export_preview_screen.dart';
import 'package:go_router/go_router.dart';
import '../../../widgets/app_dialog_actions.dart';
import '../../../widgets/app_scaffold.dart';
import '../../../widgets/student_import_modal.dart';
import '../../../widgets/student_history_modal.dart';

class MasterStudentScreen extends StatefulWidget {
  final String classId;
  const MasterStudentScreen({super.key, required this.classId});

  @override
  State<MasterStudentScreen> createState() => _MasterStudentScreenState();
}

class _MasterStudentScreenState extends State<MasterStudentScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedGender = 'all';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshData();
    });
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

  void _selectAll(List<StudentModel> allStudents) {
    setState(() {
      if (_selectedIds.length == allStudents.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.addAll(allStudents.map((s) => s.id));
      }
    });
  }

  Future<void> _handleBatchDelete() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Hapus $count Data Siswa',
          style: const TextStyle(color: Colors.red),
        ),
        content: Text(
          'Apakah Anda yakin ingin menghapus $count data siswa yang dipilih secara permanen?',
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Hapus Massal',
            isDestructive: true,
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
      final idsToDelete = _selectedIds.toList();
      final success = await masterProvider.deleteMultipleStudents(
        idsToDelete,
        widget.classId,
      );
      if (!mounted) return;
      if (success) {
        AppHelper.showSnackBar(context, '$count data siswa berhasil dihapus.');
        setState(() {
          _selectedIds.clear();
          _isSelectionMode = false;
        });
      } else {
        AppHelper.showSnackBar(
          context,
          masterProvider.errorMessage ?? 'Gagal menghapus data siswa.',
          isError: true,
        );
      }
    }
  }

  final bool _isExporting = false;

  Future<void> _handleExportExcel(
    List<StudentModel> students,
    String className,
    AuthProvider auth,
  ) async {
    if (_isExporting) return;
    if (students.isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Tidak ada data siswa untuk diekspor.',
        isError: true,
      );
      return;
    }

    final schoolName = auth.activeSchoolName.isNotEmpty
        ? auth.activeSchoolName
        : 'Sekolah';
    const headers = ['No', 'NIS', 'Nama Siswa', 'Kelas', 'No. HP Ortu'];
    final rows = students.asMap().entries.map((e) {
      final st = e.value;
      return <String>[
        '${e.key + 1}',
        st.nis ?? '-',
        st.displayName,
        className,
        st.parentPhoneNumber ?? '-',
      ];
    }).toList();

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExcelExportPreviewScreen(
          title: 'Preview Ekspor Data Siswa',
          subtitle: 'Kelas $className • $schoolName',
          headers: headers,
          rows: rows,
          onDownload: () => ExcelExportService.exportStudents(
            students: students,
            className: className,
            schoolName: schoolName,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshData() async {
    await Provider.of<MasterDataProvider>(
      context,
      listen: false,
    ).loadStudentsForClass(widget.classId);
  }

  void _showFormDialog({StudentModel? studentItem}) {
    final nameController = TextEditingController(text: studentItem?.name ?? '');
    final nicknameController = TextEditingController(
      text: studentItem?.nickname ?? '',
    );
    final nisController = TextEditingController(text: studentItem?.nis ?? '');
    final parentPhoneController = TextEditingController(
      text: studentItem?.parentPhoneNumber ?? '',
    );
    String selectedGender = studentItem?.gender ?? 'L'; // Default Laki-laki

    final masterProvider = Provider.of<MasterDataProvider>(
      context,
      listen: false,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          Theme.of(context).cardTheme.color ??
          Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              top: 24.h,
              left: 20.w,
              right: 20.w,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pull handler line
                  Center(
                    child: Container(
                      width: 40.w,
                      height: 4.h,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Text(
                    studentItem == null
                        ? 'Tambah Siswa Baru'
                        : 'Edit Data Siswa',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 20.h),

                  // Name Field
                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Nama Lengkap Siswa',
                      hintText: 'Masukkan nama lengkap siswa',
                      prefixIcon: const Icon(Icons.person_outline),
                      labelStyle: GoogleFonts.hankenGrotesk(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Nickname Field
                  TextField(
                    controller: nicknameController,
                    decoration: InputDecoration(
                      labelText: 'Nama Panggilan (Opsional)',
                      hintText: 'Contoh: Jota',
                      prefixIcon: const Icon(Icons.face_outlined),
                      labelStyle: GoogleFonts.hankenGrotesk(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // NIS Field
                  TextField(
                    controller: nisController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Nomor Induk Siswa (NIS)',
                      hintText: 'Masukkan NIS siswa (opsional)',
                      prefixIcon: const Icon(Icons.badge_outlined),
                      labelStyle: GoogleFonts.hankenGrotesk(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Parent Phone Field
                  TextField(
                    controller: parentPhoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Nomor Telepon Orang Tua',
                      hintText: 'Masukkan No. HP ortu (opsional)',
                      prefixIcon: const Icon(Icons.phone_android_outlined),
                      labelStyle: GoogleFonts.hankenGrotesk(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Gender Selection (Premium Chips)
                  Text(
                    'Jenis Kelamin',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Container(
                            alignment: Alignment.center,
                            width: double.infinity,
                            child: Text(
                              'Laki-laki',
                              style: GoogleFonts.hankenGrotesk(
                                fontWeight: FontWeight.bold,
                                color: selectedGender == 'L'
                                    ? Colors.white
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          selected: selectedGender == 'L',
                          selectedColor: const Color(0xFF2563EB),
                          backgroundColor: isDark
                              ? Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest
                              : const Color(0xFFF1F5F9),
                          side: BorderSide(
                            color: selectedGender == 'L'
                                ? const Color(0xFF2563EB)
                                : (isDark
                                      ? const Color(0xFF475569)
                                      : AppTheme.outlineVariant),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setDialogState(() {
                                selectedGender = 'L';
                              });
                            }
                          },
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: ChoiceChip(
                          label: Container(
                            alignment: Alignment.center,
                            width: double.infinity,
                            child: Text(
                              'Perempuan',
                              style: GoogleFonts.hankenGrotesk(
                                fontWeight: FontWeight.bold,
                                color: selectedGender == 'P'
                                    ? Colors.white
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          selected: selectedGender == 'P',
                          selectedColor: const Color(
                            0xFFEC4899,
                          ), // Pink for females
                          backgroundColor: isDark
                              ? Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest
                              : const Color(0xFFF1F5F9),
                          side: BorderSide(
                            color: selectedGender == 'P'
                                ? const Color(0xFFEC4899)
                                : (isDark
                                      ? const Color(0xFF475569)
                                      : AppTheme.outlineVariant),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setDialogState(() {
                                selectedGender = 'P';
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 28.h),

                  AppDialogActions(
                    padding: EdgeInsets.only(top: 8.h, bottom: 24.h),
                    cancelText: 'Batal',
                    confirmText: 'Simpan',
                    onCancel: () => Navigator.pop(context),
                    onConfirm: () async {
                      if (nameController.text.trim().isEmpty) {
                        AppHelper.showSnackBar(
                          context,
                          'Nama siswa tidak boleh kosong',
                          isError: true,
                        );
                        return;
                      }

                      bool success;
                      final newStudent = StudentModel(
                        id: studentItem?.id ?? '',
                        classId: widget.classId,
                        name: nameController.text.trim(),
                        nickname: nicknameController.text.trim().isEmpty
                            ? null
                            : nicknameController.text.trim(),
                        nis: nisController.text.trim().isEmpty
                            ? null
                            : nisController.text.trim(),
                        gender: selectedGender,
                        parentPhoneNumber:
                            parentPhoneController.text.trim().isEmpty
                            ? null
                            : parentPhoneController.text.trim(),
                      );

                      if (studentItem == null) {
                        success = await masterProvider.createStudent(
                          newStudent,
                        );
                      } else {
                        success = await masterProvider.updateStudent(
                          newStudent,
                        );
                      }

                      if (success && context.mounted) {
                        AppHelper.showSnackBar(
                          context,
                          'Data siswa berhasil disimpan!',
                        );
                        Navigator.pop(context);
                      } else if (context.mounted) {
                        AppHelper.showSnackBar(
                          context,
                          masterProvider.errorMessage ??
                              'Gagal menyimpan data siswa.',
                          isError: true,
                        );
                      }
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

  Future<void> _handleDelete(String id) async {
    final masterProvider = Provider.of<MasterDataProvider>(
      context,
      listen: false,
    );
    final success = await masterProvider.deleteStudent(id, widget.classId);
    if (success && mounted) {
      AppHelper.showSnackBar(context, 'Data siswa berhasil dihapus');
    } else if (mounted) {
      AppHelper.showSnackBar(
        context,
        masterProvider.errorMessage ?? 'Gagal menghapus data siswa.',
        isError: true,
      );
    }
  }

  Color _getEnrollmentStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'naik':
        return const Color(0xFF2563EB);
      case 'lulus':
        return const Color(0xFF1E40AF);
      case 'tidak_naik':
        return const Color(0xFFD97706);
      case 'pindah':
        return const Color(0xFF64748B);
      case 'aktif':
      default:
        return const Color(0xFF2563EB);
    }
  }

  Color _statusTextColor(Color color) {
    if (color == const Color(0xFFD97706)) return const Color(0xFFB45309);
    if (color == const Color(0xFF2563EB)) return const Color(0xFF1E40AF);
    if (color == const Color(0xFFE11D48)) return const Color(0xFFBE123C);
    if (color == const Color(0xFF64748B)) return const Color(0xFF475569);
    return color;
  }

  String _formatEnrollmentStatus(String status) {
    switch (status.toLowerCase()) {
      case 'naik':
        return 'Naik Kelas';
      case 'tidak_naik':
        return 'Tinggal Kelas';
      case 'lulus':
        return 'Lulus';
      case 'pindah':
        return 'Pindah';
      case 'tetap':
        return 'Tetap';
      case 'aktif':
      default:
        return 'Aktif';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final masterProvider = context.watch<MasterDataProvider>();
    final cls = masterProvider.classes.firstWhere(
      (c) => c.id == widget.classId,
      orElse: () =>
          ClassModel(id: '', name: 'Kelas--', periodId: '', studentCount: 0),
    );

    final totalStudents = masterProvider.students;
    final maleCount = totalStudents.where((s) => s.gender == 'L').length;
    final femaleCount = totalStudents.where((s) => s.gender == 'P').length;

    final filteredStudents = totalStudents.where((s) {
      final query = _searchQuery.toLowerCase();
      final nameMatch =
          s.name.toLowerCase().contains(query) ||
          (s.nickname?.toLowerCase().contains(query) ?? false);
      final nisMatch =
          s.nis?.toLowerCase().contains(query) ?? false;
      final matchesSearch = nameMatch || nisMatch;

      final matchesGender =
          _selectedGender == 'all' || s.gender == _selectedGender;
      return matchesSearch && matchesGender;
    }).toList();

    return AppScaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
                  tooltip: _selectedIds.length == filteredStudents.length
                      ? 'Batal Pilih Semua'
                      : 'Pilih Semua',
                  onPressed: () => _selectAll(filteredStudents),
                ),
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.redAccent),
                  tooltip: 'Hapus Massal',
                  onPressed: _selectedIds.isEmpty ? null : _handleBatchDelete,
                ),
              ],
            )
          : AppBar(
              title: Text(
                'Daftar Siswa',
                style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.bold),
              ),
              actions: [
                if (_isExporting)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.w),
                    child: Center(
                      child: SizedBox(
                        width: 18.w,
                        height: 18.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ),
                  ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded),
                  tooltip: 'Opsi Lainnya',
                  onSelected: (value) {
                    switch (value) {
                      case 'import_excel':
                        StudentImportModal.show(
                          context,
                          initialClass: cls,
                          onImportSuccess: _refreshData,
                        );
                        break;
                      case 'export_excel':
                        if (!_isExporting && filteredStudents.isNotEmpty) {
                          final authProvider = Provider.of<AuthProvider>(
                            context,
                            listen: false,
                          );
                          _handleExportExcel(
                            filteredStudents,
                            cls.name,
                            authProvider,
                          );
                        }
                        break;
                      case 'promotions':
                        context.push(
                          '/admin/master-data/student-promotions?classId=${widget.classId}',
                        );
                        break;
                      case 'batch_select':
                        _toggleSelectionMode();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'import_excel',
                      child: Row(
                        children: [
                          Icon(
                            Icons.file_upload_outlined,
                            color: const Color(0xFF2563EB),
                            size: 20.r,
                          ),
                          SizedBox(width: 12.w),
                          const Text('Impor Siswa'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'export_excel',
                      enabled: !_isExporting && filteredStudents.isNotEmpty,
                      child: Row(
                        children: [
                          Icon(
                            Icons.table_view_rounded,
                            color: (!_isExporting && filteredStudents.isNotEmpty)
                                ? const Color(0xFF2563EB)
                                : Colors.grey,
                            size: 20.r,
                          ),
                          SizedBox(width: 12.w),
                          const Text('Ekspor'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'promotions',
                      child: Row(
                        children: [
                          Icon(
                            Icons.trending_up_rounded,
                            color: const Color(0xFFD97706),
                            size: 20.r,
                          ),
                          SizedBox(width: 12.w),
                          const Text('Kenaikan & Mutasi Kelas'),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'batch_select',
                      enabled: filteredStudents.isNotEmpty,
                      child: Row(
                        children: [
                          Icon(
                            Icons.checklist_rounded,
                            color: filteredStudents.isNotEmpty
                                ? Theme.of(context).colorScheme.onSurface
                                : Colors.grey,
                            size: 20.r,
                          ),
                          SizedBox(width: 12.w),
                          const Text('Pilih Massal'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: _refreshData,
        color: AppTheme.primaryColor,
        child: masterProvider.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // Class summary header card
                  Container(
                    width: double.infinity,
                    margin: EdgeInsets.all(16.w),
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 12.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFF2563EB,
                          ).withValues(alpha: 0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            cls.name,
                            style: GoogleFonts.hankenGrotesk(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(width: 8.w),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10.w,
                            vertical: 4.h,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${filteredStudents.length} Siswa',
                            style: GoogleFonts.hankenGrotesk(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Search & Gender Filter Bar
                  AdminSearchFilterBar(
                    searchController: _searchController,
                    searchHint: 'Cari nama atau NIS siswa...',
                    searchQuery: _searchQuery,
                    onSearchChanged: (val) {
                      setState(() {
                        _searchQuery = val;
                      });
                    },
                    onSearchCleared: () {
                      setState(() {
                        _searchController.clear();
                        _searchQuery = '';
                      });
                    },
                    filterItems: [
                      AdminFilterItem(
                        id: 'all',
                        label: 'Semua',
                        count: totalStudents.length,
                      ),
                      AdminFilterItem(
                        id: 'L',
                        label: 'Laki-laki',
                        icon: Icons.male_rounded,
                        count: maleCount,
                      ),
                      AdminFilterItem(
                        id: 'P',
                        label: 'Perempuan',
                        icon: Icons.female_rounded,
                        count: femaleCount,
                      ),
                    ],
                    selectedFilterId: _selectedGender,
                    onFilterSelected: (id) {
                      setState(() {
                        _selectedGender = id;
                      });
                    },
                  ),
                  SizedBox(height: 12.h),

                  // List of students
                  Expanded(
                    child: filteredStudents.isEmpty
                        ? ListView(
                            children: [
                              SizedBox(height: 40.h),
                              AppEmptyWidget(
                                title:
                                    (_searchQuery.isEmpty &&
                                        _selectedGender == 'all')
                                    ? 'Siswa Kosong'
                                    : 'Siswa Tidak Ditemukan',
                                subtitle:
                                    (_searchQuery.isEmpty &&
                                        _selectedGender == 'all')
                                    ? 'Belum ada data siswa di kelas ini. Ketuk tombol + di bawah atau impor dari Excel.'
                                    : 'Tidak ada siswa yang cocok dengan filter atau kata pencarian Anda.',
                                icon: Icons.people_outline_rounded,
                              ),
                              if (_searchQuery.isEmpty &&
                                  _selectedGender == 'all') ...[
                                SizedBox(height: 16.h),
                                Center(
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      StudentImportModal.show(
                                        context,
                                        initialClass: cls,
                                        onImportSuccess: _refreshData,
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.file_upload_outlined,
                                    ),
                                    label: Text(
                                      'Impor Siswa dari Excel',
                                      style: GoogleFonts.hankenGrotesk(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF2563EB),
                                      side: const BorderSide(
                                        color: Color(0xFF2563EB),
                                        width: 1.5,
                                      ),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 20.w,
                                        vertical: 12.h,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          )
                        : ListView.separated(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16.w,
                              vertical: 8.h,
                            ),
                            itemCount: filteredStudents.length,
                            separatorBuilder: (context, _) =>
                                SizedBox(height: 12.h),
                            itemBuilder: (context, index) {
                              final student = filteredStudents[index];
                              final isMale = student.gender == 'L';
                              final genderColor = isMale
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFFEC4899);
                              final isSelected = _selectedIds.contains(
                                student.id,
                              );

                              return ScaleTap(
                                onTap: _isSelectionMode
                                      ? () => _toggleSelectItem(student.id)
                                      : () => StudentHistoryModal.show(
                                            context,
                                            student: student,
                                          ),
                                  onLongPress: () {
                                    if (!_isSelectionMode) {
                                      _toggleSelectionMode(
                                        initialId: student.id,
                                      );
                                    } else {
                                      _toggleSelectItem(student.id);
                                    }
                                  },
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12.w,
                                      vertical: 8.h,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? (isDark
                                                ? const Color(
                                                    0xFF1E3A8A,
                                                  ).withValues(alpha: 0.35)
                                                : const Color(0xFFEFF6FF))
                                          : (isDark
                                                ? Theme.of(
                                                    context,
                                                  ).colorScheme.surface
                                                : Colors.white),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isSelected
                                            ? const Color(0xFF2563EB)
                                            : (isDark
                                                  ? const Color(0xFF334155)
                                                  : AppTheme.outlineVariant),
                                        width: isSelected ? 1.5 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        if (_isSelectionMode) ...[
                                          Checkbox(
                                            value: isSelected,
                                            activeColor: const Color(
                                              0xFF2563EB,
                                            ),
                                            onChanged: (_) =>
                                                _toggleSelectItem(student.id),
                                          ),
                                          SizedBox(width: 4.w),
                                        ],
                                        // Initials avatar
                                        CircleAvatar(
                                          radius: 17.r,
                                          backgroundColor: genderColor
                                              .withValues(alpha: 0.1),
                                          child: Text(
                                            student.name.isNotEmpty
                                                ? student.name
                                                      .substring(0, 1)
                                                      .toUpperCase()
                                                : 'S',
                                            style: GoogleFonts.hankenGrotesk(
                                              fontWeight: FontWeight.bold,
                                              color: genderColor,
                                              fontSize: 13.sp,
                                            ),
                                          ),
                                        ),
                                        SizedBox(width: 10.w),

                                        // Student details
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                student.displayName,
                                                style:
                                                    GoogleFonts.hankenGrotesk(
                                                      fontSize: 13.sp,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.onSurface,
                                                    ),
                                              ),
                                              SizedBox(height: 2.h),
                                              Row(
                                                children: [
                                                  Text(
                                                    student.nis != null
                                                        ? 'NIS: ${student.nis}'
                                                        : 'NIS: -',
                                                    style:
                                                        GoogleFonts.hankenGrotesk(
                                                          fontSize: 11.sp,
                                                          color: Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                  Text(
                                                    '  ·  ${isMale ? 'L' : 'P'}',
                                                    style:
                                                        GoogleFonts.hankenGrotesk(
                                                          fontSize: 11.sp,
                                                          color: genderColor,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                              if (student.enrollmentStatus !=
                                                      null &&
                                                  student
                                                      .enrollmentStatus!
                                                      .isNotEmpty &&
                                                  student.enrollmentStatus !=
                                                      'aktif') ...[
                                                SizedBox(height: 3.h),
                                                Container(
                                                  padding: EdgeInsets.symmetric(
                                                    horizontal: 6.w,
                                                    vertical: 2.h,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: _getEnrollmentStatusColor(
                                                      student.enrollmentStatus!,
                                                    ).withValues(alpha: 0.12),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      6,
                                                    ),
                                                    border: Border.all(
                                                      color: _getEnrollmentStatusColor(
                                                        student
                                                            .enrollmentStatus!,
                                                      ).withValues(alpha: 0.3),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    _formatEnrollmentStatus(
                                                      student
                                                          .enrollmentStatus!,
                                                    ),
                                                    style: GoogleFonts
                                                        .hankenGrotesk(
                                                      fontSize: 9.sp,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color:
                                                          _statusTextColor(
                                                            _getEnrollmentStatusColor(
                                                              student
                                                                  .enrollmentStatus!,
                                                            ),
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              if (student.parentPhoneNumber !=
                                                      null &&
                                                  student
                                                      .parentPhoneNumber!
                                                      .isNotEmpty) ...[
                                                SizedBox(height: 2.h),
                                                Text(
                                                  'No. Ortu: ${student.parentPhoneNumber}',
                                                  style:
                                                      GoogleFonts.hankenGrotesk(
                                                        fontSize: 10.sp,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),

                                        if (!_isSelectionMode)
                                          PopupMenuButton<String>(
                                            icon: const Icon(Icons.more_vert_rounded),
                                            tooltip: 'Opsi Siswa',
                                            padding: EdgeInsets.zero,
                                            onSelected: (value) async {
                                              switch (value) {
                                                case 'history':
                                                  StudentHistoryModal.show(
                                                    context,
                                                    student: student,
                                                  );
                                                  break;
                                                case 'edit':
                                                  _showFormDialog(
                                                    studentItem: student,
                                                  );
                                                  break;
                                                case 'delete':
                                                  final confirm = await showDialog<bool>(
                                                    context: context,
                                                    builder: (context) =>
                                                        AlertDialog(
                                                          title: const Text(
                                                            'Hapus Siswa',
                                                          ),
                                                          content: Text(
                                                            'Apakah Anda yakin ingin menghapus data ${student.displayName} secara permanen?',
                                                          ),
                                                          actionsPadding: EdgeInsets.zero,
                                                          actions: [
                                                            AppDialogActions(
                                                              cancelText: 'Batal',
                                                              confirmText: 'Hapus',
                                                              isDestructive: true,
                                                              onCancel: () => Navigator.pop(context, false),
                                                              onConfirm: () => Navigator.pop(context, true),
                                                            ),
                                                          ],
                                                        ),
                                                  );
                                                  if (confirm == true) {
                                                    _handleDelete(student.id);
                                                  }
                                                  break;
                                              }
                                            },
                                            itemBuilder: (context) => [
                                              PopupMenuItem(
                                                value: 'history',
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.history_edu_outlined,
                                                      color: const Color(0xFF1E40AF),
                                                      size: 20.r,
                                                    ),
                                                    SizedBox(width: 12.w),
                                                    const Text('Histori Pendidikan'),
                                                  ],
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: 'edit',
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.edit_outlined,
                                                      color: isDark
                                                          ? const Color(0xFF93C5FD)
                                                          : const Color(0xFF2563EB),
                                                      size: 20.r,
                                                    ),
                                                    SizedBox(width: 12.w),
                                                    const Text('Edit Siswa'),
                                                  ],
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.delete_outline,
                                                      color: Colors.red,
                                                      size: 20.r,
                                                    ),
                                                    SizedBox(width: 12.w),
                                                    const Text(
                                                      'Hapus Siswa',
                                                      style: TextStyle(color: Colors.red),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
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
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showFormDialog(),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
    );
  }
}