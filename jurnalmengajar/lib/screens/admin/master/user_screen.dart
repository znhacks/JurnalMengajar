import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/master_data_provider.dart';
import '../../../providers/schedule_provider.dart';
import '../../../models/user_model.dart';
import '../../../models/teacher_model.dart';
import '../../../widgets/admin_drawer.dart';
import '../../../widgets/admin_selection_action_button.dart';
import '../../../widgets/admin_search_filter_bar.dart';
import '../../../widgets/state_widgets.dart';
import '../../../core/utils/helper.dart';
import '../../../core/constants/teacher_roles.dart';
import '../../../services/excel_export_service.dart';
import '../../../widgets/export_preview_screen.dart';
import '../../../widgets/app_dialog_actions.dart';
import '../../../widgets/app_scaffold.dart';

class MasterUserScreen extends StatefulWidget {
  const MasterUserScreen({super.key});

  @override
  State<MasterUserScreen> createState() => _MasterUserScreenState();
}

class _MasterUserScreenState extends State<MasterUserScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<UserModel> _allUsers = [];
  List<UserModel> _filteredUsers = [];
  bool _isLoading = false;
  String? _errorMessage;
  List<Map<String, dynamic>> _exitRequests = [];
  final TextEditingController _searchController = TextEditingController();
  String _selectedRole = 'all';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};
  String? _lastSchoolId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _searchController.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final auth = Provider.of<AuthProvider>(context, listen: false);
        _lastSchoolId = auth.activeSchoolId;
        _fetchUsers();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final authProvider = Provider.of<AuthProvider>(context, listen: true);
    final currentSchoolId = authProvider.activeSchoolId;
    if (_lastSchoolId != null && _lastSchoolId != currentSchoolId) {
      _lastSchoolId = currentSchoolId;
      _allUsers = [];
      _filteredUsers = [];
      _selectedIds.clear();
      _isSelectionMode = false;
      if (currentSchoolId != null && currentSchoolId.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _fetchUsers();
          }
        });
      }
    } else if (_lastSchoolId == null && currentSchoolId != null) {
      _lastSchoolId = currentSchoolId;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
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

  void _selectAll(List<UserModel> users, AuthProvider authProvider) {
    final selectableUsers = users.where((u) => u.role != 'superadmin' && u.id != authProvider.currentUser?.id).toList();
    setState(() {
      if (_selectedIds.length == selectableUsers.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.addAll(selectableUsers.map((u) => u.id));
      }
    });
  }

  Future<void> _handleBatchDeactivateUsers() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Nonaktifkan $count Guru', style: const TextStyle(color: Colors.orange)),
        content: Text(
          'Apakah Anda yakin ingin menonaktifkan $count guru yang dipilih dari sekolah ini?\n\n'
          'Guru yang dinonaktifkan tetap dapat melihat seluruh jadwal, riwayat jurnal, dan data sekolah, namun tidak dapat mengisi atau mengubah jurnal.',
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Nonaktifkan Massal',
            isDestructive: true,
            confirmButtonColor: Colors.orange,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final activeSchoolId = authProvider.activeSchoolId;
      if (activeSchoolId == null || activeSchoolId.isEmpty) return;

      setState(() {
        _isLoading = true;
      });
      final idsToDeactivate = _selectedIds.where((id) {
        final u = _allUsers.firstWhere(
          (user) => user.id == id,
          orElse: () => UserModel(id: '', email: '', fullName: '', role: 'admin'),
        );
        return u.role != 'admin' && u.role != 'superadmin' && id != authProvider.currentUser?.id;
      }).toList();

      for (final id in idsToDeactivate) {
        await authProvider.updateUserRole(
          id,
          TeacherRoles.softDeleted,
          activeSchoolId,
        );
      }
      if (!mounted) return;
      try {
        final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
        await masterProvider.deleteMultipleTeachers(idsToDeactivate);
        await masterProvider.loadAllData(activeSchoolId);
      } catch (_) {}
      if (!mounted) return;
      AppHelper.showSnackBar(context, '${idsToDeactivate.length} guru berhasil dinonaktifkan.');
      setState(() {
        _selectedIds.clear();
        _isSelectionMode = false;
      });
      _fetchUsers();
    }
  }

  bool _isExporting = false;

  Future<void> _handleExportExcel(
    List<UserModel> activeUsers,
    List<UserModel> pendingUsers,
    AuthProvider auth,
  ) async {
    if (_isExporting) return;
    final currentTabIndex = _tabController.index;

    if (currentTabIndex == 1) {
      if (pendingUsers.isEmpty) {
        AppHelper.showSnackBar(context, 'Tidak ada data pendaftaran yang menunggu persetujuan.', isError: true);
        return;
      }
      final schoolName = auth.activeSchoolName.isNotEmpty ? auth.activeSchoolName : 'Sekolah';
      await _openUsersExcelPreview(
        title: 'Preview Ekspor Pendaftaran Guru',
        subtitle: 'Guru Menunggu Persetujuan • $schoolName',
        users: pendingUsers,
        schoolName: schoolName,
        sheetName: 'Guru Menunggu Persetujuan',
      );
      return;
    }

    if (currentTabIndex == 2) {
      if (_exitRequests.isEmpty) {
        AppHelper.showSnackBar(context, 'Tidak ada pengajuan keluar untuk diekspor.', isError: true);
        return;
      }
      final schoolName = auth.activeSchoolName.isNotEmpty ? auth.activeSchoolName : 'Sekolah';
      final exitUsers = _exitRequests.map((req) {
        final userMap = req['users'] as Map<String, dynamic>? ?? {};
        return UserModel(
          id: req['id'] as String? ?? '',
          email: userMap['email'] as String? ?? '',
          fullName: userMap['full_name'] as String? ?? 'Guru',
          role: 'guru',
          membershipRole: 'guru',
          status: 'pending_exit',
          phoneNumber: userMap['phone_number'] as String?,
        );
      }).toList();
      await _openUsersExcelPreview(
        title: 'Preview Ekspor Pengajuan Keluar',
        subtitle: 'Pengajuan Keluar • $schoolName',
        users: exitUsers,
        schoolName: schoolName,
        sheetName: 'Pengajuan Keluar',
      );
      return;
    }

    // currentTabIndex == 0: Pengguna Aktif
    if (activeUsers.isEmpty) {
      AppHelper.showSnackBar(context, 'Tidak ada data pengguna aktif untuk diekspor.', isError: true);
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih Format Ekspor Excel',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                'Pilih data yang ingin diekspor untuk ${auth.activeSchoolName.isNotEmpty ? auth.activeSchoolName : "sekolah aktif"}.',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 13.sp,
                  color: Colors.grey[600],
                ),
              ),
              SizedBox(height: 16.h),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(Icons.school_rounded, color: Color(0xFF10B981)),
                ),
                title: Text(
                  'Ekspor Data Guru (Lengkap)',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Daftar guru aktif, mata pelajaran diampu, dan jadwal mengajar.',
                  style: GoogleFonts.hankenGrotesk(fontSize: 12.sp),
                ),
                onTap: () => Navigator.pop(ctx, 'guru'),
              ),
              const Divider(),
              ListTile(
                leading: Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(Icons.people_alt_rounded, color: Color(0xFF2563EB)),
                ),
                title: Text(
                  'Ekspor Semua Pengguna Aktif',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Seluruh akun pengguna aktif (guru & admin sekolah).',
                  style: GoogleFonts.hankenGrotesk(fontSize: 12.sp),
                ),
                onTap: () => Navigator.pop(ctx, 'users'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;

    setState(() => _isExporting = true);
    AppHelper.showSnackBar(context, 'Mempersiapkan file Excel...');

    try {
      final schoolName = auth.activeSchoolName.isNotEmpty ? auth.activeSchoolName : 'Sekolah';
      if (choice == 'guru') {
        final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
        final scheduleProvider = Provider.of<ScheduleProvider>(context, listen: false);

        if (masterProvider.teachers.isEmpty) {
          await masterProvider.loadAllData(auth.activeSchoolId);
        }
        if (scheduleProvider.schedules.isEmpty) {
          await scheduleProvider.loadAllSchedules(auth.activeSchoolId);
        }

        List<TeacherModel> teachers = masterProvider.teachers;
        if (teachers.isEmpty) {
          final teacherUsers = activeUsers.where((u) => u.role.toLowerCase() == 'guru' || u.membershipRole?.toLowerCase() == 'guru');
          teachers = teacherUsers.map((u) => TeacherModel(
            id: u.id,
            name: u.fullName,
            position: 'Guru',
            address: '-',
            phoneNumber: u.phoneNumber ?? '-',
            email: u.email,
          )).toList();
        }

        if (teachers.isEmpty) {
          if (mounted) {
            AppHelper.showSnackBar(context, 'Tidak ada data guru aktif untuk diekspor.', isError: true);
          }
          return;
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
      } else {
        if (!mounted) return;
        await _openUsersExcelPreview(
          title: 'Preview Ekspor Pengguna Aktif',
          subtitle: 'Pengguna Aktif • $schoolName',
          users: activeUsers,
          schoolName: schoolName,
          sheetName: 'Pengguna Aktif',
        );
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(context, 'Ekspor data gagal. Silakan coba lagi.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _openUsersExcelPreview({
    required String title,
    required String subtitle,
    required List<UserModel> users,
    required String schoolName,
    required String sheetName,
  }) async {
    const headers = ['No', 'Nama Lengkap', 'Email', 'Peran', 'No. HP', 'Status'];
    final rows = users.asMap().entries.map((e) {
      final u = e.value;
      return <String>[
        '${e.key + 1}',
        u.fullName,
        u.email,
        u.membershipRole ?? u.role,
        u.phoneNumber ?? '-',
        u.status ?? '-',
      ];
    }).toList();

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExcelExportPreviewScreen(
          title: title,
          subtitle: subtitle,
          headers: headers,
          rows: rows,
          onDownload: () => ExcelExportService.exportUsers(
            users: users,
            schoolName: schoolName,
            sheetName: sheetName,
          ),
        ),
      ),
    );
  }


  Future<void> _fetchUsers({bool isBackground = false}) async {
    if (!mounted) return;
    if (!isBackground || (_allUsers.isEmpty && _exitRequests.isEmpty)) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final currentSchoolId = authProvider.activeSchoolId;

      final usersFuture = authProvider.getAllUsers(currentSchoolId);
      final exitReqsFuture = (currentSchoolId != null && currentSchoolId.isNotEmpty)
          ? authProvider.getPendingExitRequests(currentSchoolId)
          : Future.value(<Map<String, dynamic>>[]);

      final results = await Future.wait([usersFuture, exitReqsFuture]);
      final users = results[0] as List<UserModel>;
      final exitReqs = results[1] as List<Map<String, dynamic>>;

      if (!mounted) return;
      setState(() {
        _allUsers = users;
        _onSearchChanged();
        _exitRequests = exitReqs;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  void _onSearchChanged() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredUsers = _allUsers.where((user) {
        return user.fullName.toLowerCase().contains(query) ||
               user.email.toLowerCase().contains(query);
      }).toList();
    });
  }

  Future<void> _handleRoleToggle(UserModel user, bool makeAdmin) async {
    final newRole = makeAdmin ? 'admin' : 'guru';
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    
    // Safety check: Cannot demote Admin Asli, superadmin, or current logged-in user
    if (!makeAdmin && (user.role.toLowerCase() == 'superadmin' || user.email.toLowerCase() == 'admin@jurnal.com')) {
      AppHelper.showSnackBar(
        context, 
        'Akun Administrator Utama dilindungi sistem dan tidak bisa diturunkan menjadi guru.', 
        isError: true
      );
      return;
    }

    if (!makeAdmin && user.id == authProvider.currentUser?.id) {
      AppHelper.showSnackBar(
        context, 
        'Anda tidak dapat menurunkan peran Anda sendiri untuk mencegah penguncian akun.', 
        isError: true
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(makeAdmin ? 'Jadikan Administrator' : 'Ubah Menjadi Guru'),
        content: Text(
          makeAdmin 
            ? 'Apakah Anda yakin ingin mempromosikan ${user.fullName} menjadi Administrator? Akun ini akan memiliki akses penuh ke panel admin.' 
            : 'Apakah Anda yakin ingin mengubah peran ${user.fullName} menjadi Guru? Akses administratif akan dicabut.'
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: makeAdmin ? 'Promosikan' : 'Turunkan',
            isDestructive: !makeAdmin,
            confirmButtonColor: makeAdmin ? Colors.indigo : null,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _isLoading = true;
      });

      final success = await authProvider.updateUserRole(user.id, newRole);

      if (!mounted) return;

      if (success) {
        try {
          final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
          await masterProvider.loadAllData(authProvider.activeSchoolId);
        } catch (_) {}
        if (!mounted) return;
        AppHelper.showSnackBar(context, 'Peran ${user.fullName} berhasil diperbarui menjadi ${newRole.toUpperCase()}!');
        _fetchUsers();
      } else {
        AppHelper.showSnackBar(
          context, 
          authProvider.errorMessage ?? 'Gagal memperbarui peran.', 
          isError: true
        );
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleDeactivateUser(UserModel user) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final activeSchoolId = authProvider.activeSchoolId;
    
    if (user.role == 'admin' || user.role == 'superadmin') {
      AppHelper.showSnackBar(
        context, 
        'Akun admin sekolah dilindungi sistem dan tidak dapat dinonaktifkan.', 
        isError: true
      );
      return;
    }

    if (user.id == authProvider.currentUser?.id) {
      AppHelper.showSnackBar(
        context, 
        'Anda tidak dapat menonaktifkan akun Anda sendiri.', 
        isError: true
      );
      return;
    }

    if (activeSchoolId == null || activeSchoolId.isEmpty) {
      AppHelper.showSnackBar(context, 'ID Sekolah tidak valid.', isError: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nonaktifkan Guru', style: TextStyle(color: Colors.orange)),
        content: Text(
          'Apakah Anda yakin ingin menonaktifkan guru ${user.fullName} di sekolah ini?\n\n'
          'Guru yang dinonaktifkan tetap dapat melihat jadwal, riwayat jurnal, dan data sekolah, namun tidak dapat mengisi atau mengubah jurnal di sekolah ini.',
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Nonaktifkan',
            isDestructive: true,
            confirmButtonColor: Colors.orange,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _isLoading = true;
      });

      final success = await authProvider.updateUserRole(
        user.id,
        TeacherRoles.softDeleted,
        activeSchoolId,
      );
      
      if (!mounted) return;

      if (success) {
        try {
          final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
          await masterProvider.deleteTeacher(user.id);
          await masterProvider.loadAllData(activeSchoolId);
        } catch (_) {}
        if (!mounted) return;
        AppHelper.showSnackBar(context, 'Guru ${user.fullName} berhasil dinonaktifkan.');
        _fetchUsers();
      } else {
        AppHelper.showSnackBar(
          context, 
          authProvider.errorMessage ?? 'Gagal menonaktifkan guru.', 
          isError: true
        );
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleReactivateUser(UserModel user) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final activeSchoolId = authProvider.activeSchoolId;

    if (activeSchoolId == null || activeSchoolId.isEmpty) {
      AppHelper.showSnackBar(context, 'ID Sekolah tidak valid.', isError: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aktifkan Kembali Guru', style: TextStyle(color: Colors.green)),
        content: Text(
          'Apakah Anda yakin ingin mengaktifkan kembali guru ${user.fullName}?\n\n'
          'Akun ini akan dapat kembali mengisi dan mengubah jurnal di sekolah ini.',
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Aktifkan',
            confirmButtonColor: Colors.green,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _isLoading = true;
      });

      final success = await authProvider.updateUserRole(
        user.id,
        'guru',
        activeSchoolId,
      );
      
      if (!mounted) return;

      if (success) {
        try {
          final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
          await masterProvider.loadAllData(activeSchoolId);
        } catch (_) {}
        if (!mounted) return;
        AppHelper.showSnackBar(context, 'Guru ${user.fullName} berhasil diaktifkan kembali.');
        _fetchUsers();
      } else {
        AppHelper.showSnackBar(
          context, 
          authProvider.errorMessage ?? 'Gagal mengaktifkan kembali guru.', 
          isError: true
        );
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleApproveUser(UserModel user) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final targetRole = user.role.toLowerCase() == 'admin' ? 'admin' : 'guru';
    final targetRoleLabel = targetRole == 'admin' ? 'Admin Cadangan' : 'Guru';
    
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Setujui Pendaftaran $targetRoleLabel'),
        content: Text('Apakah Anda yakin ingin menyetujui pendaftaran ${user.fullName} sebagai $targetRoleLabel?'),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Setujui',
            confirmButtonColor: Colors.green,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final oldUsers = List<UserModel>.from(_allUsers);
      final oldFiltered = List<UserModel>.from(_filteredUsers);

      // Optimistic update: instantly remove from pending list so UI responds in 0ms
      setState(() {
        _allUsers.removeWhere((u) => u.id == user.id && u.isPending);
        _filteredUsers.removeWhere((u) => u.id == user.id && u.isPending);
      });

      final success = await authProvider.updateUserRole(user.id, targetRole, authProvider.activeSchoolId);

      if (!mounted) return;

      if (success) {
        AppHelper.showSnackBar(context, 'Akun ${user.fullName} berhasil disetujui sebagai ${targetRoleLabel.toUpperCase()}!');
        final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
        // Refresh master data and users in background
        masterProvider.loadAllData(authProvider.activeSchoolId);
        _fetchUsers(isBackground: true);
      } else {
        // Rollback on failure
        setState(() {
          _allUsers = oldUsers;
          _filteredUsers = oldFiltered;
        });
        AppHelper.showSnackBar(
          context, 
          authProvider.errorMessage ?? 'Gagal menyetujui pendaftaran.', 
          isError: true
        );
      }
    }
  }

  Future<void> _handleRejectUser(UserModel user) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tolak Permintaan', style: TextStyle(color: Colors.red)),
        content: Text('Apakah Anda yakin ingin menolak permintaan bergabung ${user.fullName}?'),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Batal',
            confirmText: 'Tolak',
            isDestructive: true,
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final oldUsers = List<UserModel>.from(_allUsers);
      final oldFiltered = List<UserModel>.from(_filteredUsers);

      // Optimistic update: instantly remove from pending list so UI responds in 0ms
      setState(() {
        _allUsers.removeWhere((u) => u.id == user.id && u.isPending);
        _filteredUsers.removeWhere((u) => u.id == user.id && u.isPending);
      });

      final success = await authProvider.rejectJoinRequest(user.id, authProvider.activeSchoolId);
      
      if (!mounted) return;

      if (success) {
        AppHelper.showSnackBar(context, 'Permintaan bergabung ${user.fullName} berhasil ditolak.');
        _fetchUsers(isBackground: true);
      } else {
        // Rollback on failure
        setState(() {
          _allUsers = oldUsers;
          _filteredUsers = oldFiltered;
        });
        AppHelper.showSnackBar(
          context, 
          authProvider.errorMessage ?? 'Gagal menolak permintaan.', 
          isError: true
        );
      }
    }
  }

  Widget _buildUserList(List<UserModel> users, AuthProvider authProvider, {required bool isPendingTab}) {
    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      itemCount: users.length,
      separatorBuilder: (context, index) => SizedBox(height: 8.h),
      itemBuilder: (context, index) {
        final user = users[index];
        final isAdmin = user.role == 'admin' || user.role == 'superadmin';
        final isSuperAdmin = user.role.toLowerCase() == 'superadmin';
        final isCurrentUser = user.id == authProvider.currentUser?.id;
        final isSelectable = !isSuperAdmin && !isCurrentUser && !isAdmin;
        final isSelected = _selectedIds.contains(user.id);

        final isDark = Theme.of(context).brightness == Brightness.dark;

        return InkWell(
          key: ValueKey('user_tile_${user.id}'),
          onTap: (_isSelectionMode && isSelectable)
              ? () => _toggleSelectItem(user.id)
              : null,
          onLongPress: isSelectable
              ? () {
                  if (!_isSelectionMode) {
                    _toggleSelectionMode(initialId: user.id);
                  } else {
                    _toggleSelectItem(user.id);
                  }
                }
              : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: isSelected
                  ? (isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.35) : const Color(0xFFEFF6FF))
                  : (isDark ? Theme.of(context).colorScheme.surface : Colors.white),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFF2563EB)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                width: isSelected ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                if (_isSelectionMode) ...[
                  if (isSelectable)
                    Checkbox(
                      value: isSelected,
                      activeColor: const Color(0xFF2563EB),
                      onChanged: (_) => _toggleSelectItem(user.id),
                    )
                  else
                    SizedBox(width: 24.w),
                  SizedBox(width: 4.w),
                ],
                // Avatar & Role Tag
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      key: ValueKey('user_avatar_${user.id}_${user.photoUrl}'),
                      radius: 24.r,
                      backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      backgroundImage: user.photoUrl != null && user.photoUrl!.startsWith('http')
                          ? CachedNetworkImageProvider(user.photoUrl!)
                          : null,
                      onBackgroundImageError: (exception, stackTrace) {
                        debugPrint('Error loading avatar for ${user.id}: $exception');
                      },
                      child: user.photoUrl == null || !user.photoUrl!.startsWith('http')
                          ? Icon(Icons.person_outline, size: 24.r, color: Colors.grey[400])
                          : null,
                    ),
                    SizedBox(height: 4.h),
                    // Role badge under avatar
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                      decoration: BoxDecoration(
                        color: isPendingTab
                            ? (isDark ? const Color(0xFF78350F).withValues(alpha: 0.35) : const Color(0xFFFFFBEB))
                            : user.isSoftDeleted
                                ? (isDark ? const Color(0xFF7C2D12).withValues(alpha: 0.35) : const Color(0xFFFFEDD5))
                                : (isAdmin 
                                    ? (isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.35) : const Color(0xFFEFF6FF)) 
                                    : (isDark ? const Color(0xFF134E4A).withValues(alpha: 0.35) : const Color(0xFFF0FDFA))),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isPendingTab
                              ? (isDark ? const Color(0xFF92400E) : const Color(0xFFFDE68A))
                              : user.isSoftDeleted
                                  ? (isDark ? const Color(0xFFC2410C) : const Color(0xFFFDBA74))
                                  : (isAdmin 
                                      ? (isDark ? const Color(0xFF1E40AF) : const Color(0xFFC7D2FE)) 
                                      : (isDark ? const Color(0xFF115E59) : const Color(0xFFCCFBF1)))
                        ),
                      ),
                      child: Text(
                        isPendingTab
                            ? 'PENDING'
                            : (user.isSoftDeleted ? 'NONAKTIF' : user.role.toUpperCase()),
                        style: TextStyle(
                          fontSize: 8.sp,
                          fontWeight: FontWeight.bold,
                          color: isPendingTab
                              ? (isDark ? const Color(0xFFFED7AA) : const Color(0xFFD97706))
                              : user.isSoftDeleted
                                  ? (isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C))
                                  : (isAdmin 
                                      ? (isDark ? const Color(0xFFDBEAFE) : const Color(0xFF2563EB)) 
                                      : (isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0D9488))),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.fullName,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        user.email,
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (user.position != null && user.position!.isNotEmpty) ...[
                        SizedBox(height: 2.h),
                        Text(
                          user.position!,
                          style: TextStyle(
                            fontSize: 11.sp,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (user.phoneNumber != null && user.phoneNumber!.isNotEmpty) ...[
                        SizedBox(height: 2.h),
                        Text(
                          'Telp: ${user.phoneNumber}',
                          style: TextStyle(
                            fontSize: 11.sp,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                      if (isCurrentUser) ...[
                        SizedBox(height: 2.h),
                        Text(
                          '(Akun Anda)',
                          style: TextStyle(
                            fontSize: 10.sp,
                            color: Colors.grey[450],
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                
                // Action panel
                if (!_isSelectionMode) ...[
                  if (isPendingTab) ...[
                    // Approval Action Buttons (Setujui, Tolak)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ElevatedButton(
                          onPressed: () => _handleApproveUser(user),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8.r),
                            ),
                          ),
                          child: Text('Terima', style: TextStyle(fontSize: 12.sp)),
                        ),
                        SizedBox(height: 6.h),
                        OutlinedButton(
                          onPressed: () => _handleRejectUser(user),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8.r),
                            ),
                          ),
                          child: Text('Tolak', style: TextStyle(fontSize: 12.sp)),
                        ),
                      ],
                    ),
                  ] else ...[
                    // Switch to make admin, Deactivate / Reactivate button for Users
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 0.75,
                          child: Switch(
                            value: isAdmin,
                            activeThumbColor: const Color(0xFF2563EB),
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            onChanged: (isSuperAdmin || isCurrentUser || user.isSoftDeleted || user.email.toLowerCase() == 'admin@jurnal.com')
                                ? null
                                : (val) => _handleRoleToggle(user, val),
                          ),
                        ),
                        Text(
                          'Admin',
                          style: TextStyle(
                            fontSize: 9.sp,
                            color: (isSuperAdmin || isCurrentUser || user.isSoftDeleted) 
                                ? Colors.grey[400] 
                                : Colors.grey[600],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (!isSuperAdmin && !isCurrentUser && !isAdmin) ...[
                      if (user.isSoftDeleted)
                        IconButton(
                          tooltip: 'Aktifkan Kembali Guru',
                          icon: const Icon(Icons.check_circle_outline_rounded, color: Colors.green),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => _handleReactivateUser(user),
                        )
                      else
                        IconButton(
                          tooltip: 'Nonaktifkan Guru',
                          icon: const Icon(Icons.person_off_rounded, color: Colors.orange),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => _handleDeactivateUser(user),
                        ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final authProvider = context.watch<AuthProvider>();

    final isSuperAdminUser = authProvider.currentUser?.role.toLowerCase() == 'superadmin';

    final totalActiveUsers = _allUsers.where((u) => !u.isPending && u.status != 'pending' && u.status != 'pending_exit').toList();
    final totalGuruCount = totalActiveUsers.where((u) => (u.role.toLowerCase() == 'guru' || u.role.toLowerCase() == 'teacher') && !u.isSoftDeleted).length;
    final totalNonaktifCount = totalActiveUsers.where((u) => u.isSoftDeleted).length;
    final totalAdminCount = totalActiveUsers.where((u) => u.role.toLowerCase() == 'admin' || u.role.toLowerCase() == 'superadmin').length;

    final activeUsers = _filteredUsers.where((u) {
      // Guru yang belum disetujui (pending) DILARANG masuk Pengguna!
      if (u.isPending || u.status == 'pending' || u.role.toLowerCase() == 'pending_guru') return false;
      if (u.status != null && u.status != 'active' && u.status != 'deactivated') return false;
      final r = u.role.toLowerCase();
      final isRole = r == 'guru' || r == 'admin' || r == 'superadmin' || r == 'teacher' || TeacherRoles.isSoftDeleted(r);
      if (!isRole) return false;

      if (_selectedRole == 'all') return true;
      if (_selectedRole == 'admin') return r == 'admin' || r == 'superadmin';
      if (_selectedRole == 'guru') return (r == 'guru' || r == 'teacher') && !u.isSoftDeleted;
      if (_selectedRole == 'nonaktif') return u.isSoftDeleted;
      return true;
    }).toList();

    // Filtering pending users:
    // Superadmin sees all pending (guru & admin), Admin Sekolah only sees pending guru for their own school.
    final pendingUsers = _filteredUsers.where((u) {
      final isPending = u.isPending || u.role.toLowerCase() == 'pending_guru' || u.status == 'pending';
      if (u.role.toLowerCase() == 'pending_admin') {
        return isSuperAdminUser;
      }
      return isPending;
    }).toList();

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
                  title: Text('${_selectedIds.length} Terpilih', style: const TextStyle(color: Colors.white)),
                  actions: [
                    IconButton(
                      icon: const Icon(
                        Icons.checklist_rounded,
                        color: Colors.white,
                      ),
                      tooltip: _selectedIds.length == _filteredUsers.length ? 'Batal Pilih Semua' : 'Pilih Semua',
                      onPressed: () => _selectAll(_filteredUsers, authProvider),
                    ),
                    IconButton(
                      icon: const Icon(Icons.person_off_rounded, color: Colors.orangeAccent),
                      tooltip: 'Nonaktifkan Massal',
                      onPressed: _selectedIds.isEmpty ? null : _handleBatchDeactivateUsers,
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
                  title: const Text('User & Hak Akses'),
                  actions: [
                    IconButton(
                      icon: _isExporting
                          ? SizedBox(
                              width: 18.w,
                              height: 18.w,
                              child: const CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB)),
                            )
                          : const Icon(Icons.table_view_rounded, color: Color(0xFF10B981)),
                      tooltip: 'Ekspor Excel',
                      onPressed: (_isExporting || _filteredUsers.isEmpty)
                          ? null
                          : () {
                              final authProvider = Provider.of<AuthProvider>(context, listen: false);
                              _handleExportExcel(activeUsers, pendingUsers, authProvider);
                            },
                    ),
                    AdminSelectionActionButton(
                      onPressed: _filteredUsers.isEmpty ? null : () => _toggleSelectionMode(),
                    ),
                  ],
                bottom: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: const Color(0xFF2563EB),
                  unselectedLabelColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                  indicatorColor: const Color(0xFF2563EB),
                  indicatorWeight: 2.5,
                  indicatorSize: TabBarIndicatorSize.label,
                  dividerColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                  dividerHeight: 1,
                  tabs: [
                    _buildTab('Aktif', 0),
                    _buildTab(
                      'Pending',
                      pendingUsers.length,
                      badgeColor: Colors.red,
                    ),
                    _buildTab(
                      'Keluar',
                      _exitRequests.length,
                      badgeColor: Colors.orange,
                    ),
                  ],
                ),
        ),
        drawer: const AdminDrawer(currentRoute: '/admin/master-data/users'),
        body: SafeArea(
          child: _isLoading && _allUsers.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
                  ? AppErrorWidget(
                      message: _errorMessage!,
                      onRetry: _fetchUsers,
                    )
                  : Column(
                      children: [
                        // Search & Role Filter Bar
                        AdminSearchFilterBar(
                          searchController: _searchController,
                          searchHint: 'Cari nama atau email pengguna...',
                          searchQuery: _searchController.text,
                          onSearchChanged: (_) => _onSearchChanged(),
                          onSearchCleared: () {
                            _searchController.clear();
                            _onSearchChanged();
                          },
                          filterItems: _tabController.index == 0
                              ? [
                                  AdminFilterItem(
                                    id: 'all',
                                    label: 'Semua',
                                    count: totalActiveUsers.length,
                                  ),
                                  AdminFilterItem(
                                    id: 'guru',
                                    label: 'Guru',
                                    count: totalGuruCount,
                                  ),
                                  if (totalNonaktifCount > 0)
                                    AdminFilterItem(
                                      id: 'nonaktif',
                                      label: 'Nonaktif',
                                      count: totalNonaktifCount,
                                    ),
                                  AdminFilterItem(
                                    id: 'admin',
                                    label: 'Admin',
                                    count: totalAdminCount,
                                  ),
                                ]
                              : null,
                          selectedFilterId: _selectedRole,
                          onFilterSelected: (id) {
                            setState(() {
                              _selectedRole = id;
                            });
                          },
                        ),
                        SizedBox(height: 8.h),
                        Expanded(
                          child: TabBarView(
                            controller: _tabController,
                            children: [
                              RefreshIndicator(
                                onRefresh: _fetchUsers,
                                color: const Color(0xFF2563EB),
                                child: activeUsers.isEmpty
                                    ? ListView(
                                        physics: const AlwaysScrollableScrollPhysics(),
                                        children: [
                                          SizedBox(height: 80.h),
                                          const AppEmptyWidget(
                                            title: 'Pengguna Tidak Ditemukan',
                                            subtitle: 'Tidak ada pengguna aktif terdaftar.',
                                          ),
                                        ],
                                      )
                                    : _buildUserList(activeUsers, authProvider, isPendingTab: false),
                              ),
                              RefreshIndicator(
                                onRefresh: _fetchUsers,
                                color: const Color(0xFF2563EB),
                                child: pendingUsers.isEmpty
                                    ? ListView(
                                        physics: const AlwaysScrollableScrollPhysics(),
                                        children: [
                                          SizedBox(height: 80.h),
                                          const AppEmptyWidget(
                                            title: 'Tidak Ada Permintaan',
                                            subtitle: 'Tidak ada guru dalam status pending.',
                                          ),
                                        ],
                                      )
                                    : _buildUserList(pendingUsers, authProvider, isPendingTab: true),
                              ),
                              RefreshIndicator(
                                onRefresh: _fetchUsers,
                                color: const Color(0xFF2563EB),
                                child: _buildExitRequestsList(authProvider),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }


  Widget _buildExitRequestsList(AuthProvider authProvider) {
    if (_exitRequests.isEmpty) {
      return const AppEmptyWidget(
        title: 'Tidak Ada Permintaan Keluar',
        subtitle: 'Tidak ada permintaan keluar dari guru.',
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView.builder(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      itemCount: _exitRequests.length,
      itemBuilder: (context, index) {
        final req = _exitRequests[index];
        final membershipId = req['id'] as String;
        final userMap = req['users'] as Map<String, dynamic>? ?? {};
        final name = userMap['full_name'] as String? ?? 'Guru';
        final email = userMap['email'] as String? ?? '';
        final photoUrl = userMap['photo_url'] as String?;

                    final role = (req['role'] as String? ?? 'guru').toUpperCase();
                    return Card(
                      margin: EdgeInsets.only(bottom: 12.h),
                      elevation: 0,
                      color: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(12.w),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 24.r,
                              backgroundColor: isDark
                                  ? const Color(0xFF1E3A8A).withValues(alpha: 0.35)
                                  : const Color(0xFFEFF6FF),
                              backgroundImage: photoUrl != null && photoUrl.startsWith('http')
                                  ? CachedNetworkImageProvider(photoUrl)
                                  : null,
                              onBackgroundImageError: (exception, stackTrace) {
                                debugPrint('Error loading sheet avatar: $exception');
                              },
                              child: photoUrl == null || !photoUrl.startsWith('http')
                                  ? Text(
                                      name.isNotEmpty ? name[0].toUpperCase() : 'G',
                                      style: TextStyle(
                                        fontSize: 16.sp,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
                                      ),
                                    )
                                  : null,
                            ),
                            SizedBox(width: 12.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                  SizedBox(height: 2.h),
                                  Text(
                                    email,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  SizedBox(height: 4.h),
                                  Container(
                                    padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(6.r),
                                    ),
                                    child: Text(
                                      'Pengajuan Keluar: $role',
                                      style: TextStyle(
                                        fontSize: 10.sp,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              children: [
                                ElevatedButton(
                                  onPressed: () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (context) => AlertDialog(
                                        title: const Text('Setujui Pengajuan Keluar'),
                                        content: Text('Apakah Anda yakin ingin menyetujui pengajuan keluar untuk $name sebagai peran $role? Peran $role tidak akan lagi aktif untuk akun ini di sekolah ini.'),
                                        actionsPadding: EdgeInsets.zero,
                                        actions: [
                                          AppDialogActions(
                                            cancelText: 'Batal',
                                            confirmText: 'Setujui',
                                            confirmButtonColor: Colors.green,
                                            onCancel: () => Navigator.pop(context, false),
                                            onConfirm: () => Navigator.pop(context, true),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed == true) {
                                      final oldExitRequests = List<Map<String, dynamic>>.from(_exitRequests);
                                      setState(() {
                                        _exitRequests.removeWhere((req) => req['id'] == membershipId);
                                      });
                                      final success = await authProvider.approveExitRequest(membershipId);
                                      if (!context.mounted) return;
                                      if (success) {
                                        final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
                                        masterProvider.loadAllData(authProvider.activeSchoolId);
                                        AppHelper.showSnackBar(context, 'Berhasil menyetujui pengajuan keluar peran $role untuk $name');
                                        _fetchUsers(isBackground: true);
                                      } else {
                                        setState(() {
                                          _exitRequests = oldExitRequests;
                                        });
                                        AppHelper.showSnackBar(
                                          context,
                                          authProvider.errorMessage ?? 'Gagal memproses pengajuan',
                                          isError: true,
                                        );
                                      }
                                    }
                                  },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                      ),
                      child: Text('Terima', style: TextStyle(fontSize: 12.sp)),
                    ),
                    SizedBox(height: 6.h),
                    OutlinedButton(
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Tolak Pengajuan Keluar'),
                            content: Text('Apakah Anda yakin ingin menolak pengajuan keluar untuk $name? Status keanggotaan akan dikembalikan ke Aktif.'),
                            actionsPadding: EdgeInsets.zero,
                            actions: [
                              AppDialogActions(
                                cancelText: 'Batal',
                                confirmText: 'Tolak',
                                isDestructive: true,
                                onCancel: () => Navigator.pop(context, false),
                                onConfirm: () => Navigator.pop(context, true),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) {
                          final oldExitRequests = List<Map<String, dynamic>>.from(_exitRequests);
                          setState(() {
                            _exitRequests.removeWhere((req) => req['id'] == membershipId);
                          });
                          final success = await authProvider.rejectExitRequest(membershipId);
                          if (!context.mounted) return;
                          if (success) {
                            final masterProvider = Provider.of<MasterDataProvider>(context, listen: false);
                            masterProvider.loadAllData(authProvider.activeSchoolId);
                            AppHelper.showSnackBar(context, 'Berhasil menolak pengajuan keluar untuk $name');
                            _fetchUsers(isBackground: true);
                          } else {
                            setState(() {
                              _exitRequests = oldExitRequests;
                            });
                            AppHelper.showSnackBar(
                              context,
                              authProvider.errorMessage ?? 'Gagal memproses pengajuan',
                              isError: true,
                            );
                          }
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                      ),
                      child: Text('Tolak', style: TextStyle(fontSize: 12.sp)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Tab _buildTab(String label, int count, {IconData? icon, Color? badgeColor}) {
    final color = badgeColor ?? const Color(0xFF2563EB);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18.r),
            SizedBox(width: 8.w),
          ],
          Text(
            label,
            style: GoogleFonts.hankenGrotesk(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (count > 0) ...[
            SizedBox(width: 6.w),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
              decoration: BoxDecoration(
                color: isDark ? color.withValues(alpha: 0.25) : color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isDark ? color.withValues(alpha: 0.4) : color.withValues(alpha: 0.2),
                  width: 0.8,
                ),
              ),
              child: Text(
                '$count',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
