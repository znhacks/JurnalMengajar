import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/school_model.dart';
import '../../models/settings_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/master_data_provider.dart';
import '../../repositories/supabase_auth_repository.dart';
import '../../widgets/admin_drawer.dart';
import '../../core/constants/plan_benefits.dart';
import '../../core/utils/helper.dart';
import '../../core/services/cache_service.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_dialog_actions.dart';

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _daysController = TextEditingController();

  final _supervisorFormKey = GlobalKey<FormState>();
  final _supervisorNameController = TextEditingController();
  final _supervisorNipController = TextEditingController();
  bool _isSavingSupervisor = false;

  final _noboxApiKeyController = TextEditingController();
  final _noboxAccountIdController = TextEditingController();
  bool _obscureApiKey = true;
  String? _lastSchoolId;
  bool _isEditingApiKey = false;
  bool _isEditingAccountId = false;

  // ── Identitas Sekolah & Kop Surat ──
  final _schoolIdentityFormKey = GlobalKey<FormState>();
  final _governmentHeaderController = TextEditingController();
  final _departmentHeaderController = TextEditingController();
  final _schoolNameController = TextEditingController();
  final _schoolAddressController = TextEditingController();
  final _schoolPostalCodeController = TextEditingController();
  final _schoolPhoneController = TextEditingController();
  final _schoolEmailController = TextEditingController();
  final _schoolWebsiteController = TextEditingController();
  final _schoolNpsnController = TextEditingController();
  final _schoolNssController = TextEditingController();
  bool _isSavingSchoolIdentity = false;
  bool _syncedFromFullSchool = false;
  Uint8List? _pendingLogoBytes;
  String? _pendingLogoFileName;
  bool _removeSchoolLogo = false;

  // ── Kode Gabung Guru (1 tabel berisi kode agar guru bisa
  // bergabung tanpa kode asli) ──
  final _joinCodeController = TextEditingController();
  String? _teachingPlaceSchoolId;
  bool _isSavingTeachingPlace = false;

  String _selectedTimezone = 'WIB';
  bool _isSavingTimezone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadSettings();
      }
    });
  }

  Future<void> _loadSettings() async {
    final settingsProvider = Provider.of<SettingsProvider>(
      context,
      listen: false,
    );
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await settingsProvider.loadSettings();
    if (settingsProvider.settings != null) {
      _daysController.text =
          '${settingsProvider.settings!.maxJournalInputDays}';
      if (_supervisorNameController.text.isEmpty &&
          settingsProvider.settings!.supervisorName != null) {
        _supervisorNameController.text =
            settingsProvider.settings!.supervisorName!;
      }
      if (_supervisorNipController.text.isEmpty &&
          settingsProvider.settings!.supervisorNip != null) {
        _supervisorNipController.text =
            settingsProvider.settings!.supervisorNip!;
      }
    }
    final activeSchool = authProvider.activeSchool;
    if (activeSchool != null) {
      if (mounted) {
        setState(() {
          _selectedTimezone = activeSchool.timezone;
        });
      }
      if (activeSchool.supervisorName != null &&
          activeSchool.supervisorName!.isNotEmpty) {
        _supervisorNameController.text = activeSchool.supervisorName!;
      }
      if (activeSchool.supervisorNip != null &&
          activeSchool.supervisorNip!.isNotEmpty) {
        _supervisorNipController.text = activeSchool.supervisorNip!;
      }
    }
  }

  Future<void> _loadNoboxForSchool(String schoolId) async {
    _lastSchoolId = schoolId;
    final settingsProvider = Provider.of<SettingsProvider>(
      context,
      listen: false,
    );
    await settingsProvider.loadNoboxConfig(schoolId);
    if (mounted) {
      final config = settingsProvider.noboxConfig;
      if (config != null && config.hasApiKey) {
        _noboxApiKeyController.text = config.maskedApiKey ?? '';
        _noboxAccountIdController.text = config.accountId;
        setState(() {
          _isEditingApiKey = false;
          _isEditingAccountId = false;
        });
      } else {
        _noboxApiKeyController.clear();
        _noboxAccountIdController.clear();
        setState(() {
          _isEditingApiKey = true;
          _isEditingAccountId = true;
        });
      }
    }
  }

  Future<void> _handleSaveNoboxApiKey(String schoolId) async {
    String rawKey = _noboxApiKeyController.text.trim();
    final rawAccountId = _noboxAccountIdController.text.trim();

    // Jika API Key dikosongkan namun ID Akun diisi, gunakan master API Key
    if (rawKey.isEmpty && rawAccountId.isNotEmpty) {
      rawKey = 'Nobox-2e4323d173294c3ab4a72709740af1cf';
      _noboxApiKeyController.text = rawKey;
    }

    if (rawKey.isEmpty && rawAccountId.isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Masukkan ID Akun atau API Key NoBox.ai',
        isError: true,
      );
      return;
    }

    final settingsProvider = Provider.of<SettingsProvider>(
      context,
      listen: false,
    );
    final success = await settingsProvider.saveNoboxApiKey(
      schoolId: schoolId,
      apiKey: rawKey,
      accountId: rawAccountId,
    );

    if (mounted) {
      if (success) {
        setState(() {
          _isEditingApiKey = false;
          _isEditingAccountId = false;
          final config = settingsProvider.noboxConfig;
          _noboxApiKeyController.text = config?.maskedApiKey ?? '';
          _noboxAccountIdController.text = config?.accountId ?? '';
        });
        AppHelper.showSnackBar(
          context,
          'Konfigurasi NoBox.ai berhasil disimpan!',
        );
      } else {
        AppHelper.showSnackBar(
          context,
          settingsProvider.noboxErrorMessage ?? 'Gagal menyimpan konfigurasi.',
          isError: true,
        );
      }
    }
  }

  Future<void> _handleTestNoboxConnection(String schoolId) async {
    final settingsProvider = Provider.of<SettingsProvider>(
      context,
      listen: false,
    );
    final res = await settingsProvider.testNoboxConnection(schoolId);
    if (mounted) {
      final isSuccess = res['success'] == true;
      final msg =
          res['message']?.toString() ??
          (isSuccess ? 'Koneksi NoBox.ai berhasil!' : 'Koneksi gagal.');
      AppHelper.showSnackBar(context, msg, isError: !isSuccess);
    }
  }

  @override
  void dispose() {
    _daysController.dispose();
    _noboxApiKeyController.dispose();
    _noboxAccountIdController.dispose();
    _supervisorNameController.dispose();
    _supervisorNipController.dispose();
    _governmentHeaderController.dispose();
    _departmentHeaderController.dispose();
    _schoolNameController.dispose();
    _schoolAddressController.dispose();
    _schoolPostalCodeController.dispose();
    _schoolPhoneController.dispose();
    _schoolEmailController.dispose();
    _schoolWebsiteController.dispose();
    _schoolNpsnController.dispose();
    _schoolNssController.dispose();
    _joinCodeController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_formKey.currentState!.validate()) {
      final days = int.tryParse(_daysController.text.trim());
      if (days == null || days < 0) {
        AppHelper.showSnackBar(
          context,
          'Batas hari harus berupa angka positif',
          isError: true,
        );
        return;
      }

      final settingsProvider = Provider.of<SettingsProvider>(
        context,
        listen: false,
      );
      final currentSettings = settingsProvider.settings;
      if (currentSettings != null) {
        final newSettings = currentSettings.copyWith(maxJournalInputDays: days);
        final success = await settingsProvider.saveSettings(newSettings);

        if (success && mounted) {
          AppHelper.showSnackBar(
            context,
            'Pengaturan sistem berhasil disimpan!',
          );
        } else if (mounted) {
          AppHelper.showSnackBar(
            context,
            settingsProvider.errorMessage ?? 'Gagal menyimpan pengaturan.',
            isError: true,
          );
        }
      }
    }
  }

  Future<void> _handleSaveSupervisor() async {
    if (_isSavingSupervisor) return;
    final name = _supervisorNameController.text.trim();
    final nip = _supervisorNipController.text.trim();

    setState(() {
      _isSavingSupervisor = true;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final settingsProvider = Provider.of<SettingsProvider>(
        context,
        listen: false,
      );
      final masterProvider = Provider.of<MasterDataProvider>(
        context,
        listen: false,
      );

      final activeSchoolId =
          authProvider.activeSchoolId ?? authProvider.activeSchool?.id;

      // 1. Save to settings table
      final currentSettings =
          settingsProvider.settings ??
          SettingsModel(id: 'default', maxJournalInputDays: 3);
      final updatedSettings = currentSettings.copyWith(
        supervisorName: name.isNotEmpty ? name : null,
        supervisorNip: nip.isNotEmpty ? nip : null,
        clearSupervisor: name.isEmpty && nip.isEmpty,
      );
      final settingsOk = await settingsProvider.saveSettings(updatedSettings);
      if (!settingsOk) {
        if (mounted) {
          AppHelper.showSnackBar(
            context,
            settingsProvider.errorMessage ?? 'Gagal menyimpan data supervisor.',
            isError: true,
          );
        }
        return;
      }

      // 2. Update schools table if activeSchoolId exists
      if (activeSchoolId != null && activeSchoolId.isNotEmpty) {
        await Supabase.instance.client
            .from('schools')
            .update({
              'supervisor_name': name.isNotEmpty ? name : null,
              'supervisor_nip': nip.isNotEmpty ? nip : null,
              'headmaster_name': name.isNotEmpty ? name : null,
              'headmaster_nip': nip.isNotEmpty ? nip : null,
            })
            .eq('id', activeSchoolId);

        // Invalidate cache and reload school details
        await CacheService().remove('active_school_$activeSchoolId');
        await authProvider.fetchActiveSchoolDetails();
        await masterProvider.loadAllData(activeSchoolId);
      }

      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Data Supervisor / Kepala Sekolah berhasil disimpan!',
        );
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal menyimpan data supervisor: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingSupervisor = false;
        });
      }
    }
  }

  Future<void> _handleSaveTimezone(String? schoolId) async {
    if (schoolId == null || schoolId.isEmpty || _isSavingTimezone) return;

    setState(() {
      _isSavingTimezone = true;
    });

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);

      // 1. Simpan ke local preferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('school_timezone_$schoolId', _selectedTimezone);

      // 2. Simpan ke database Supabase schools jika kolom tersedia
      try {
        await Supabase.instance.client
            .from('schools')
            .update({'timezone': _selectedTimezone})
            .eq('id', schoolId);
      } catch (e) {
        debugPrint('Catatan: update timezone di tabel schools: $e');
      }

      // 3. Invalidate cache dan reload active school
      await CacheService().remove('active_school_$schoolId');
      await authProvider.fetchActiveSchoolDetails();

      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Zona waktu sekolah berhasil diatur ke $_selectedTimezone!',
        );
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal menyimpan zona waktu: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingTimezone = false;
        });
      }
    }
  }

  /// Isi field Identitas Sekolah & Kode Gabung Guru dari data sekolah aktif.
  /// Dipanggil sekali setiap ganti sekolah agar ketikan admin tidak tertimpa.
  void _syncTeachingPlaceControllers(SchoolModel s) {
    _joinCodeController.text = s.joinCode ?? '';
    _governmentHeaderController.text = s.governmentHeader ?? '';
    _departmentHeaderController.text = s.departmentHeader ?? '';
    _schoolNameController.text = s.name;
    _schoolAddressController.text = s.address ?? '';
    _schoolPostalCodeController.text = s.postalCode ?? '';
    _schoolPhoneController.text = s.phone ?? '';
    _schoolEmailController.text = s.email ?? '';
    _schoolWebsiteController.text = s.website ?? '';
    _schoolNpsnController.text = s.npsn ?? '';
    _schoolNssController.text = s.nss ?? '';
  }

  String? _trimmedOrNull(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  Future<void> _pickSchoolLogo(ImageSource source) async {
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 95,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      setState(() {
        _pendingLogoBytes = bytes;
        _pendingLogoFileName = picked.name;
        _removeSchoolLogo = false;
      });
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal memilih logo sekolah: $e',
          isError: true,
        );
      }
    }
  }

  void _showLogoSourcePicker() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih Logo Sekolah',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 12.h),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Galeri'),
                subtitle: const Text('Disarankan PNG transparan atau JPG'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _pickSchoolLogo(ImageSource.gallery);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Kamera'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _pickSchoolLogo(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSaveSchoolIdentity(String? schoolId) async {
    if (_isSavingSchoolIdentity) return;
    if (!(_schoolIdentityFormKey.currentState?.validate() ?? true)) return;
    if (schoolId == null || schoolId.isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Data sekolah belum tersedia.',
        isError: true,
      );
      return;
    }

    setState(() {
      _isSavingSchoolIdentity = true;
    });

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final previousName = authProvider.activeSchool?.name.trim() ?? '';
    final newName = _schoolNameController.text.trim();

    try {
      String? nextLogoUrl;
      bool shouldUpdateLogo = false;
      if (_pendingLogoBytes != null) {
        final repo = SupabaseAuthRepository(Supabase.instance.client);
        nextLogoUrl = await repo.uploadSchoolLogo(
          _pendingLogoBytes!,
          _pendingLogoFileName ?? 'logo.png',
          schoolId,
        );
        shouldUpdateLogo = true;
      } else if (_removeSchoolLogo) {
        nextLogoUrl = null;
        shouldUpdateLogo = true;
      }

      await Supabase.instance.client
          .from('schools')
          .update({
            'name': newName,
            if (shouldUpdateLogo) 'logo_url': nextLogoUrl,
            'government_header': _trimmedOrNull(_governmentHeaderController),
            'department_header': _trimmedOrNull(_departmentHeaderController),
            'address': _trimmedOrNull(_schoolAddressController),
            'postal_code': _trimmedOrNull(_schoolPostalCodeController),
            'phone': _trimmedOrNull(_schoolPhoneController),
            'email': _trimmedOrNull(_schoolEmailController),
            'website': _trimmedOrNull(_schoolWebsiteController),
            'npsn': _trimmedOrNull(_schoolNpsnController),
            'nss': _trimmedOrNull(_schoolNssController),
          })
          .eq('id', schoolId);

      if (newName != previousName) {
        try {
          await Supabase.instance.client
              .from('users')
              .update({'school_name': newName})
              .eq('school_id', schoolId);
        } catch (_) {}
      }

      if (shouldUpdateLogo) {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        if (mounted) {
          setState(() {
            _pendingLogoBytes = null;
            _pendingLogoFileName = null;
            _removeSchoolLogo = false;
          });
        }
      }

      await CacheService().remove('active_school_$schoolId');
      await authProvider.fetchActiveSchoolDetails();
      if (newName != previousName || shouldUpdateLogo) {
        await authProvider.loadUserMemberships();
      }

      if (mounted) {
        AppHelper.showSnackBar(context, 'Identitas sekolah berhasil disimpan!');
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal menyimpan identitas sekolah: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingSchoolIdentity = false;
        });
      }
    }
  }

  Future<void> _handleSaveTeachingPlace(String? schoolId) async {
    if (_isSavingTeachingPlace) return;
    if (schoolId == null || schoolId.isEmpty) {
      AppHelper.showSnackBar(
        context,
        'Data sekolah belum tersedia.',
        isError: true,
      );
      return;
    }
    final code = _joinCodeController.text.trim();
    final norm = code.toUpperCase().replaceAll(RegExp(r'\s+'), '');

    setState(() {
      _isSavingTeachingPlace = true;
    });

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final masterProvider = Provider.of<MasterDataProvider>(
      context,
      listen: false,
    );

    try {
      // Kode tidak boleh dipakai sekolah lain.
      if (norm.isNotEmpty) {
        try {
          final dup = await Supabase.instance.client
              .from('schools')
              .select('id, join_code')
              .ilike('join_code', code);
          for (final item in (dup as List)) {
            final m = item as Map<String, dynamic>;
            final j = (m['join_code'] as String? ?? '')
                .toUpperCase()
                .replaceAll(RegExp(r'\s+'), '');
            if (j.isNotEmpty && j == norm && (m['id'] as String?) != schoolId) {
              if (mounted) {
                AppHelper.showSnackBar(
                  context,
                  'Kode sudah dipakai sekolah lain.',
                  isError: true,
                );
              }
              return;
            }
          }
        } catch (e) {
          if (e.toString().contains('join_code')) {
            if (mounted) {
              AppHelper.showSnackBar(
                context,
                'Fitur kode gabung belum aktif. Silakan hubungi administrator sistem.',
                isError: true,
              );
            }
            return;
          }
        }
      }

      try {
        await Supabase.instance.client
            .from('schools')
            .update({'join_code': norm.isNotEmpty ? code : null})
            .eq('id', schoolId);
      } catch (e) {
        if (e.toString().contains('join_code')) {
          if (mounted) {
            AppHelper.showSnackBar(
              context,
              'Fitur kode gabung belum aktif. Silakan hubungi administrator sistem.',
              isError: true,
            );
          }
          return;
        }
        rethrow;
      }

      await CacheService().remove('active_school_$schoolId');
      await authProvider.fetchActiveSchoolDetails();
      await masterProvider.loadAllData(schoolId);

      if (mounted) {
        AppHelper.showSnackBar(
          context,
          norm.isNotEmpty
              ? 'Kode sekolah berhasil disimpan!'
              : 'Kode sekolah dinonaktifkan.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal menyimpan kode gabung: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingTeachingPlace = false;
        });
      }
    }
  }

  void _showActivationCodeDialog() {
    final codeController = TextEditingController();
    bool isChecking = false;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20.r),
            ),
            title: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(
                    Icons.vpn_key_rounded,
                    color: Color(0xFF2563EB),
                    size: 22,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    'Ganti Kode Aktivasi',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Masukkan kode aktivasi sekolah (format UUID) yang diperoleh dari JM-Panel:',
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 16.h),
                TextField(
                  controller: codeController,
                  decoration: InputDecoration(
                    labelText: 'Kode Aktivasi Sekolah (UUID)',
                    hintText: 'Contoh: e4d585a7-23b3-494d-885e-1f282f05c54a',
                    prefixIcon: const Icon(Icons.key_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                ),
              ],
            ),
            actionsPadding: EdgeInsets.zero,
            actions: [
              AppDialogActions(
                cancelText: 'Batal',
                confirmText: 'Cek Kode',
                isConfirmLoading: isChecking,
                onCancel: () => Navigator.pop(dialogContext),
                onConfirm: () async {
                  final code = codeController.text.trim();
                  if (code.isEmpty) {
                    AppHelper.showSnackBar(
                      context,
                      'Silakan masukkan kode terlebih dahulu.',
                      isError: true,
                    );
                    return;
                  }

                  setModalState(() => isChecking = true);
                  final masterProvider = Provider.of<MasterDataProvider>(
                    context,
                    listen: false,
                  );

                  final matchedSchool = await masterProvider
                      .validateActivationCode(code);
                  if (!dialogContext.mounted || !mounted) return;
                  setModalState(() => isChecking = false);

                  if (matchedSchool != null) {
                    Navigator.pop(dialogContext);
                    _showConfirmationDialog(matchedSchool, code);
                  } else {
                    AppHelper.showSnackBar(
                      context,
                      'Kode aktivasi tidak valid',
                      isError: true,
                    );
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _showConfirmationDialog(SchoolModel matchedSchool, String code) {
    final isUltra = matchedSchool.isUltra;
    final isEnterprise = matchedSchool.isEnterprise;
    final isPro = matchedSchool.isPro;
    final planName = matchedSchool.plan.toUpperCase();
    final benefits = planBenefitsFor(matchedSchool.plan);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final themeColor = isUltra
        ? const Color(0xFF1E40AF)
        : (isEnterprise
              ? const Color(0xFF2563EB)
              : (isPro ? const Color(0xFFB45309) : const Color(0xFF64748B)));

    showDialog(
      context: context,
      builder: (confirmCtx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22.r),
        ),
        title: Row(
          children: [
            Icon(
              isUltra
                  ? Icons.verified_rounded
                  : (isEnterprise
                        ? Icons.business_center_rounded
                        : (isPro
                              ? Icons.workspace_premium_rounded
                              : Icons.school_rounded)),
              color: themeColor,
              size: 28,
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Text(
                'Konfirmasi Paket $planName',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Detail paket yang akan diterapkan untuk sekolah ini:',
                style: TextStyle(
                  fontSize: 13.sp,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 14.h),
              Container(
                padding: EdgeInsets.all(14.w),
                decoration: BoxDecoration(
                  color: isUltra
                      ? (isDark
                            ? const Color(0xFF1E3A8A).withValues(alpha: 0.35)
                            : const Color(0xFFDBEAFE))
                      : (isEnterprise
                            ? (isDark
                                  ? const Color(
                                      0xFF1E3A8A,
                                    ).withValues(alpha: 0.35)
                                  : const Color(0xFFEFF6FF))
                            : (isPro
                                  ? (isDark
                                        ? const Color(
                                            0xFF78350F,
                                          ).withValues(alpha: 0.35)
                                        : const Color(0xFFFFFBEB))
                                  : (isDark
                                        ? const Color(
                                            0xFF334155,
                                          ).withValues(alpha: 0.35)
                                        : const Color(0xFFF1F5F9)))),
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(
                    color: themeColor.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            matchedSchool.name.isNotEmpty
                                ? matchedSchool.name
                                : 'Sekolah Anda',
                            style: GoogleFonts.hankenGrotesk(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8.w,
                            vertical: 3.h,
                          ),
                          decoration: BoxDecoration(
                            color: themeColor,
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          child: Text(
                            benefits.label,
                            style: TextStyle(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 6.h),
                    Text(
                      'Kode: ${matchedSchool.code ?? code}',
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: isUltra
                            ? (isDark
                                  ? const Color(0xFFDDD6FE)
                                  : const Color(0xFF1E40AF))
                            : (isEnterprise
                                  ? (isDark
                                        ? const Color(0xFFBAE6FD)
                                        : const Color(0xFF2563EB))
                                  : (isPro
                                        ? (isDark
                                              ? const Color(0xFFFED7AA)
                                              : const Color(0xFF92400E))
                                        : (isDark
                                              ? const Color(0xFF93C5FD)
                                              : const Color(0xFF1E40AF)))),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Divider(
                      height: 16,
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.people_outline_rounded,
                          size: 16.sp,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          'Kapasitas Maksimal: ${matchedSchool.maxTeachers} Guru',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      benefits.tagline,
                      style: TextStyle(
                        fontSize: 12.sp,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    ...benefits.features.map(
                      (feature) => Padding(
                        padding: EdgeInsets.only(bottom: 4.h),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 15.sp,
                              color: themeColor,
                            ),
                            SizedBox(width: 6.w),
                            Expanded(
                              child: Text(
                                feature,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  height: 1.35,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          AppDialogActions(
            cancelText: 'Edit',
            confirmText: 'Lanjut & Terapkan',
            confirmColor: themeColor,
            onCancel: () {
              Navigator.pop(confirmCtx);
              _showActivationCodeDialog();
            },
            onConfirm: () async {
              Navigator.pop(confirmCtx);
              final authProvider = Provider.of<AuthProvider>(
                context,
                listen: false,
              );
              final masterProvider = Provider.of<MasterDataProvider>(
                context,
                listen: false,
              );
              final userId = authProvider.currentUser?.id;

              try {
                final currentSchoolId =
                    authProvider.activeSchoolId ?? matchedSchool.id;

                // 1. Update schools table according to JM Panel activation architecture
                final updatedSchool = await masterProvider
                    .activateSchoolWithCode(
                      currentSchoolId: currentSchoolId,
                      activationCode: code,
                    );

                // 2. Connect user to school with role 'admin' in user_schools if not yet connected
                if (userId != null) {
                  final supabase = Supabase.instance.client;
                  final existing = await supabase
                      .from('user_schools')
                      .select('id')
                      .eq('user_id', userId)
                      .eq('school_id', updatedSchool.id)
                      .eq('role', 'admin')
                      .maybeSingle();

                  if (existing == null) {
                    await supabase.from('user_schools').upsert({
                      'user_id': userId,
                      'school_id': updatedSchool.id,
                      'role': 'admin',
                      'status': 'active',
                    }, onConflict: 'user_id, school_id, role');
                  }
                }

                // 3. Update active school & refresh
                await authProvider.switchActiveSchool(
                  updatedSchool.id,
                  updatedSchool.name,
                  'admin',
                );
                await authProvider.loadUserMemberships();
                await masterProvider.loadAllData(updatedSchool.id);

                if (mounted) {
                  setState(() {});
                  final displayName = updatedSchool.name.trim().isNotEmpty
                      ? updatedSchool.name
                      : (authProvider.activeSchoolName.trim().isNotEmpty
                            ? authProvider.activeSchoolName
                            : 'Sekolah');
                  AppHelper.showSnackBar(
                    context,
                    'Selamat! Paket ${updatedSchool.plan.toUpperCase()} untuk $displayName berhasil diaktifkan.',
                  );
                }
              } catch (e) {
                if (mounted) {
                  String errorMsg = e.toString();
                  if (errorMsg.startsWith('Exception: ')) {
                    errorMsg = errorMsg.substring('Exception: '.length);
                  }
                  AppHelper.showSnackBar(
                    context,
                    'Gagal mengaktifkan paket: $errorMsg',
                    isError: true,
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _launchJMPanel() async {
    final url = Uri.parse('https://jurnalmengajar.com');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          AppHelper.showSnackBar(
            context,
            'Tidak dapat membuka tautan jurnalmengajar.com',
            isError: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal membuka browser: $e',
          isError: true,
        );
      }
    }
  }

  /// Satu baris tabel Kode Gabung Guru: kolom label + kolom isian.
  TableRow _teachingPlaceInputRow({
    required String label,
    required TextEditingController controller,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    bool showCopy = false,
  }) {
    return TableRow(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
          child: Text(
            label,
            style: GoogleFonts.hankenGrotesk(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: TextStyle(
              fontSize: 13.sp,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: 12.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 10.w,
                vertical: 9.h,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10.r),
              ),
              suffixIcon: showCopy
                  ? IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      tooltip: 'Salin Kode',
                      onPressed: () {
                        final t = controller.text.trim();
                        if (t.isEmpty) {
                          AppHelper.showSnackBar(
                            context,
                            'Belum ada kode untuk disalin.',
                            isError: true,
                          );
                          return;
                        }
                        Clipboard.setData(ClipboardData(text: t));
                        AppHelper.showSnackBar(
                          context,
                          'Kode sekolah disalin!',
                        );
                      },
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final settingsProvider = context.watch<SettingsProvider>();
    final masterProvider = context.watch<MasterDataProvider>();
    final isLoading = settingsProvider.isLoading || masterProvider.isLoading;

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

    final isEnterprise = school?.isEnterprise ?? false;
    final isUltra = school?.isUltra ?? false;
    final isPro = school?.isPro ?? false;
    final isFree = school?.isFree ?? (!isEnterprise && !isUltra && !isPro);
    final maxTeachers =
        school?.maxTeachers ??
        (isEnterprise ? 999 : (isUltra ? 150 : (isPro ? 50 : 30)));
    final currentTeacherCount = masterProvider.teachers
        .where((t) => !t.isDeleted)
        .length;
    final usagePercent = maxTeachers > 0
        ? (currentTeacherCount / maxTeachers).clamp(0.0, 1.0)
        : 0.0;

    final activeSchoolId = authProvider.activeSchoolId ?? school?.id;
    if (activeSchoolId != null && activeSchoolId != _lastSchoolId) {
      _lastSchoolId = activeSchoolId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadNoboxForSchool(activeSchoolId);
        }
      });
    }

    // Sinkronkan identitas & kode gabung setiap ganti sekolah atau ketika detail
    // penuh sekolah selesai dimuat (sekali saja agar ketikan admin aman).
    final tpSchool = school;
    final hasFullSchool = authProvider.activeSchool != null;
    final isSchoolChanged =
        tpSchool != null && tpSchool.id != _teachingPlaceSchoolId;
    if (tpSchool != null &&
        (isSchoolChanged || (hasFullSchool && !_syncedFromFullSchool))) {
      _teachingPlaceSchoolId = tpSchool.id;
      _syncedFromFullSchool = hasFullSchool;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            if (isSchoolChanged) {
              _pendingLogoBytes = null;
              _pendingLogoFileName = null;
              _removeSchoolLogo = false;
            }
            _syncTeachingPlaceControllers(tpSchool);
          });
        }
      });
    }

    final noboxConfig = settingsProvider.noboxConfig;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DefaultTabController(
      length: 3,
      child: AppScaffold(
        appBar: AppBar(
          title: Text(
            'Pengaturan Sekolah',
            style: GoogleFonts.hankenGrotesk(
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
          bottom: TabBar(
            labelColor: const Color(0xFF2563EB),
            unselectedLabelColor: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant,
            indicatorColor: const Color(0xFF2563EB),
            indicatorWeight: 3,
            labelStyle: GoogleFonts.hankenGrotesk(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
            ),
            unselectedLabelStyle: GoogleFonts.hankenGrotesk(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
            ),
            tabs: const [
              Tab(icon: Icon(Icons.school_outlined, size: 20), text: 'Sekolah'),
              Tab(
                icon: Icon(Icons.notifications_active_outlined, size: 20),
                text: 'Notifikasi',
              ),
              Tab(
                icon: Icon(Icons.workspace_premium_outlined, size: 20),
                text: 'Paket',
              ),
            ],
          ),
        ),
        drawer: const AdminDrawer(currentRoute: '/admin/settings'),
        body: SafeArea(
          child: isLoading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  children: [
                    // TAB 1: Sekolah (Kode Sekolah, Identitas & Kop, Input, Supervisor)
                    SingleChildScrollView(
                      padding: EdgeInsets.all(18.w),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSchoolCodeCard(isLoading, activeSchoolId),
                          SizedBox(height: 12.h),
                          _buildSchoolIdentityCard(
                            isLoading,
                            activeSchoolId,
                            school?.logoUrl,
                          ),
                          SizedBox(height: 12.h),
                          _buildJournalInputCard(isLoading),
                          SizedBox(height: 12.h),
                          _buildTimezoneCard(isLoading, activeSchoolId),
                          SizedBox(height: 12.h),
                          _buildSupervisorCard(isLoading),
                        ],
                      ),
                    ),
                    // TAB 2: Notifikasi (NoBox.ai)
                    SingleChildScrollView(
                      padding: EdgeInsets.all(18.w),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildNotificationCard(
                            noboxConfig,
                            activeSchoolId,
                            settingsProvider,
                          ),
                        ],
                      ),
                    ),
                    // TAB 3: Paket (Plan & Kapasitas Langganan)
                    SingleChildScrollView(
                      padding: EdgeInsets.all(18.w),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSubscriptionAndPerksCard(
                            school,
                            isUltra,
                            isEnterprise,
                            isPro,
                            isFree,
                            currentTeacherCount,
                            maxTeachers,
                            usagePercent,
                            isDark,
                            isLoading,
                            activeSchoolId,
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

  // ─── 1. KARTU PAKET BERLANGGANAN & PERKS ────────────────────────
  Widget _buildSubscriptionAndPerksCard(
    SchoolModel? school,
    bool isUltra,
    bool isEnterprise,
    bool isPro,
    bool isFree,
    int currentTeacherCount,
    int maxTeachers,
    double usagePercent,
    bool isDark,
    bool isLoading,
    String? activeSchoolId,
  ) {
    final planKey = isUltra
        ? 'ultra'
        : (isEnterprise ? 'enterprise' : (isPro ? 'pro' : 'free'));
    final benefits = planBenefitsFor(planKey);
    final accentColor = isUltra
        ? const Color(0xFF1E40AF)
        : (isEnterprise
              ? const Color(0xFF2563EB)
              : (isPro ? const Color(0xFFB45309) : const Color(0xFF64748B)));
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18.r),
        side: BorderSide(
          color: isUltra
              ? const Color(0xFF1E40AF).withValues(alpha: 0.6)
              : (isEnterprise
                    ? const Color(0xFF2563EB).withValues(alpha: 0.6)
                    : (isPro
                          ? const Color(0xFFB45309).withValues(alpha: 0.5)
                          : Colors.grey.withValues(alpha: 0.25))),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(18.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: Plan Badge & School Info
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(10.w),
                        decoration: BoxDecoration(
                          color: isUltra
                              ? const Color(0xFF1E40AF)
                              : (isEnterprise
                                    ? const Color(0xFF2563EB)
                                    : (isPro
                                          ? const Color(0xFFB45309)
                                          : const Color(0xFF64748B))),
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                        child: Icon(
                          isUltra
                              ? Icons.verified_rounded
                              : (isEnterprise
                                    ? Icons.business_center_rounded
                                    : (isPro
                                          ? Icons.workspace_premium_rounded
                                          : Icons.school_rounded)),
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Paket Aplikasi',
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              benefits.label,
                              style: GoogleFonts.hankenGrotesk(
                                fontSize: 18.sp,
                                fontWeight: FontWeight.w900,
                                color: isUltra
                                    ? const Color(0xFF1E40AF)
                                    : (isEnterprise
                                          ? const Color(0xFF2563EB)
                                          : (isPro
                                                ? const Color(0xFFB45309)
                                                : Theme.of(
                                                    context,
                                                  ).colorScheme.onSurface)),
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 5.h,
                  ),
                  decoration: BoxDecoration(
                    color: isUltra
                        ? const Color(0xFF1E40AF)
                        : (isEnterprise
                              ? const Color(0xFF2563EB)
                              : (isPro
                                    ? const Color(0xFFB45309)
                                    : const Color(0xFF64748B))),
                    borderRadius: BorderRadius.circular(20.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isUltra
                            ? Icons.verified_rounded
                            : (isEnterprise
                                  ? Icons.business_center_rounded
                                  : (isPro
                                        ? Icons.workspace_premium_rounded
                                        : Icons.check_rounded)),
                        size: 14.sp,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        isFree ? 'GRATIS' : 'AKTIF',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 16.h),

            // School name and Code Row
            Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          school?.name ?? 'Sekolah',
                          style: GoogleFonts.hankenGrotesk(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          'Kode Plan: ${school?.activePlanCode ?? '-'}',
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (school?.subscriptionUntil != null && !isFree) ...[
                          SizedBox(height: 3.h),
                          Text(
                            isUltra
                                ? 'Masa Aktif Ultra: s/d ${AppHelper.formatDate(school!.subscriptionUntil!)}'
                                : (isEnterprise
                                      ? 'Masa Aktif Enterprise: s/d ${AppHelper.formatDate(school!.subscriptionUntil!)}'
                                      : 'Masa Aktif Pro: s/d ${AppHelper.formatDate(school!.subscriptionUntil!)}'),
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: isUltra
                                  ? const Color(0xFF1E40AF)
                                  : (isEnterprise
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFFB45309)),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (school != null && school.activePlanCode != '-')
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      tooltip: 'Salin Kode',
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: school.activePlanCode),
                        );
                        AppHelper.showSnackBar(context, 'Kode plan disalin!');
                      },
                    ),
                ],
              ),
            ),
            SizedBox(height: 16.h),

            // Teacher Quota Progress Indicator
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Kapasitas Guru Terdaftar',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  '$currentTeacherCount / $maxTeachers Guru',
                  style: GoogleFonts.hankenGrotesk(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.bold,
                    color: currentTeacherCount >= maxTeachers
                        ? const Color(0xFFBE123C)
                        : (isUltra
                              ? const Color(0xFF1E40AF)
                              : (isEnterprise
                                    ? const Color(0xFF2563EB)
                                    : const Color(0xFF2563EB))),
                  ),
                ),
              ],
            ),
            SizedBox(height: 6.h),
            ClipRRect(
              borderRadius: BorderRadius.circular(6.r),
              child: LinearProgressIndicator(
                value: usagePercent,
                minHeight: 8.h,
                backgroundColor: Colors.grey.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation<Color>(
                  currentTeacherCount >= maxTeachers
                      ? const Color(0xFFBE123C)
                      : (isUltra
                            ? const Color(0xFF1E40AF)
                            : (isEnterprise
                                  ? const Color(0xFF2563EB)
                                  : (isPro
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF2563EB)))),
                ),
              ),
            ),
            SizedBox(height: 16.h),

            // Keunggulan paket aktif (disamakan dengan web panel)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(12.w),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Keunggulan Paket',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    benefits.tagline,
                    style: TextStyle(
                      fontSize: 12.sp,
                      height: 1.4,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  ...benefits.features.map(
                    (feature) => Padding(
                      padding: EdgeInsets.only(bottom: 6.h),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 15.sp,
                            color: accentColor,
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Text(
                              feature,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                height: 1.35,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 18.h),

            // Action Buttons: Ganti Kode & Kelola Langganan
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _showActivationCodeDialog,
                    icon: const Icon(Icons.vpn_key_rounded, size: 18),
                    label: Text(
                      'Ganti Kode',
                      style: GoogleFonts.hankenGrotesk(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _launchJMPanel,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(
                      'Kelola',
                      style: GoogleFonts.hankenGrotesk(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── KARTU KODE SEKOLAH (UNTUK GABUNG GURU) ─────────────────────────
  Widget _buildSchoolCodeCard(bool isLoading, String? activeSchoolId) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18.r),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.25), width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(18.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(
                    Icons.school_rounded,
                    color: Color(0xFF2563EB),
                    size: 20,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    'Kode Sekolah',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Text(
              'Guru menggunakan kode ini saat membuat akun / mendaftar agar otomatis terhubung ke sekolah.',
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const Divider(height: 24),
            Container(
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(1.1),
                  1: FlexColumnWidth(1.9),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  _teachingPlaceInputRow(
                    label: 'Kode',
                    controller: _joinCodeController,
                    hint: 'Contoh: SMKN11-MALANG',
                    showCopy: true,
                  ),
                ],
              ),
            ),
            SizedBox(height: 14.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (_isSavingTeachingPlace || isLoading)
                    ? null
                    : () => _handleSaveTeachingPlace(activeSchoolId),
                icon: _isSavingTeachingPlace
                    ? SizedBox(
                        width: 18.w,
                        height: 18.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.key_rounded),
                label: Text(
                  _isSavingTeachingPlace ? 'Menyimpan...' : 'Simpan',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdentityTextField({
    required String label,
    required TextEditingController controller,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization textCapitalization = TextCapitalization.none,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w600),
        ),
        SizedBox(height: 6.h),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          maxLines: maxLines,
          validator: validator,
          style: TextStyle(fontSize: 13.5.sp),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              fontSize: 12.5.sp,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 12.w,
              vertical: 11.h,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.r),
            ),
          ),
        ),
      ],
    );
  }

  // ─── 1B. IDENTITAS SEKOLAH SECTION ───────────────────────────────
  Widget _buildSchoolLogoField(String? currentLogoUrl) {
    final trimmedCurrent = currentLogoUrl?.trim();
    final hasCurrentUrl = trimmedCurrent != null && trimmedCurrent.isNotEmpty;
    final hasLogo =
        _pendingLogoBytes != null || (!_removeSchoolLogo && hasCurrentUrl);

    Widget preview;
    if (_pendingLogoBytes != null) {
      preview = Image.memory(_pendingLogoBytes!, fit: BoxFit.contain);
    } else if (!_removeSchoolLogo && hasCurrentUrl) {
      preview = Image.network(
        trimmedCurrent,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => Icon(
          Icons.school_outlined,
          size: 28,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    } else {
      preview = Icon(
        Icons.school_outlined,
        size: 28,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }

    final buttonPadding = EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 64.w,
          height: 64.w,
          padding: EdgeInsets.all(6.w),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: Colors.grey.withValues(alpha: 0.28),
              width: 1,
            ),
          ),
          child: Center(child: preview),
        ),
        SizedBox(width: 14.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Logo Sekolah',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              SizedBox(height: 10.h),
              Wrap(
                spacing: 8.w,
                runSpacing: 8.h,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _isSavingSchoolIdentity
                        ? null
                        : _showLogoSourcePicker,
                    style: OutlinedButton.styleFrom(
                      padding: buttonPadding,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      hasLogo ? 'Ganti' : 'Pilih',
                      style: TextStyle(fontSize: 12.5.sp),
                    ),
                  ),
                  if (hasLogo)
                    OutlinedButton(
                      onPressed: _isSavingSchoolIdentity
                          ? null
                          : () {
                              setState(() {
                                _pendingLogoBytes = null;
                                _pendingLogoFileName = null;
                                _removeSchoolLogo = true;
                              });
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: BorderSide(
                          color: Colors.red.withValues(alpha: 0.55),
                        ),
                        padding: buttonPadding,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text('Hapus', style: TextStyle(fontSize: 12.5.sp)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSchoolIdentityCard(
    bool isLoading,
    String? activeSchoolId,
    String? currentLogoUrl,
  ) {
    return Form(
      key: _schoolIdentityFormKey,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18.r),
          side: BorderSide(
            color: Colors.grey.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(18.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: const Icon(
                      Icons.account_balance_outlined,
                      color: Color(0xFF2563EB),
                      size: 20,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      'Identitas Sekolah',
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10.h),
              Text(
                'Informasi sekolah dan header instansi untuk profil serta laporan cetak.',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const Divider(height: 24),
              _buildSchoolLogoField(currentLogoUrl),
              SizedBox(height: 14.h),
              _buildIdentityTextField(
                label: 'Pemerintah Daerah / Instansi',
                controller: _governmentHeaderController,
                hint: 'Mis. PEMERINTAH PROVINSI JAWA TIMUR',
                textCapitalization: TextCapitalization.characters,
              ),
              SizedBox(height: 12.h),
              _buildIdentityTextField(
                label: 'Dinas Terkait',
                controller: _departmentHeaderController,
                hint: 'Mis. DINAS PENDIDIKAN',
                textCapitalization: TextCapitalization.characters,
              ),
              const Divider(height: 24),
              _buildIdentityTextField(
                label: 'Nama Sekolah *',
                controller: _schoolNameController,
                hint: 'Mis. SMKN 11 Malang',
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Nama sekolah wajib diisi';
                  }
                  return null;
                },
              ),
              SizedBox(height: 12.h),
              _buildIdentityTextField(
                label: 'Alamat',
                controller: _schoolAddressController,
                hint: 'Jl. Raya Pelabuhan No. 1, Malang',
                maxLines: 2,
              ),
              SizedBox(height: 12.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildIdentityTextField(
                      label: 'Kode Pos',
                      controller: _schoolPostalCodeController,
                      hint: '65148',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: _buildIdentityTextField(
                      label: 'Telepon',
                      controller: _schoolPhoneController,
                      hint: '0341-801395',
                      keyboardType: TextInputType.phone,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12.h),
              _buildIdentityTextField(
                label: 'Email',
                controller: _schoolEmailController,
                hint: 'info@sekolah.sch.id',
                keyboardType: TextInputType.emailAddress,
              ),
              SizedBox(height: 12.h),
              _buildIdentityTextField(
                label: 'Website',
                controller: _schoolWebsiteController,
                hint: 'https://sekolah.sch.id',
                keyboardType: TextInputType.url,
              ),
              SizedBox(height: 12.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildIdentityTextField(
                      label: 'NPSN',
                      controller: _schoolNpsnController,
                      hint: '20533814',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: _buildIdentityTextField(
                      label: 'NSS',
                      controller: _schoolNssController,
                      hint: 'Opsional',
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: (_isSavingSchoolIdentity || isLoading)
                      ? null
                      : () => _handleSaveSchoolIdentity(activeSchoolId),
                  icon: _isSavingSchoolIdentity
                      ? SizedBox(
                          width: 18.w,
                          height: 18.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded),
                  label: Text(
                    _isSavingSchoolIdentity ? 'Menyimpan...' : 'Simpan',
                    style: GoogleFonts.hankenGrotesk(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── 2. PENGATURAN INPUT JURNAL SECTION ─────────────────────────
  Widget _buildJournalInputCard(bool isLoading) {
    return Form(
      key: _formKey,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18.r),
          side: BorderSide(
            color: Colors.grey.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(18.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: const Icon(
                      Icons.timer_outlined,
                      color: Color(0xFF2563EB),
                      size: 20,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      'Batasan Penginputan Jurnal',
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10.h),
              Text(
                'Tentukan batas waktu (dalam hari) bagi guru untuk mengisi jurnal setelah jadwal mengajar selesai.',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const Divider(height: 24),

              Text(
                'Batas Waktu Input (Hari) *',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8.h),
              TextFormField(
                controller: _daysController,
                keyboardType: TextInputType.number,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Batas hari tidak boleh kosong';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  hintText: 'Contoh: 3',
                  suffixText: 'Hari',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
              ),
              SizedBox(height: 18.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: isLoading ? null : _handleSave,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(
                    'Simpan',
                    style: GoogleFonts.hankenGrotesk(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── 3. PENGATURAN ZONA WAKTU SEKOLAH ─────────────────────────
  Widget _buildTimezoneCard(bool isLoading, String? activeSchoolId) {
    final timezones = [
      {
        'code': 'WIB',
        'label': 'WIB',
        'desc': 'Waktu Indonesia Barat (Sumatera, Jawa, Kalbar, Kalteng)',
      },
      {
        'code': 'WITA',
        'label': 'WITA',
        'desc':
            'Waktu Indonesia Tengah (Sulawesi, Bali, NTB, NTT, Kalsel, Kaltim, Kaltara)',
      },
      {
        'code': 'WIT',
        'label': 'WIT',
        'desc': 'Waktu Indonesia Timur (Maluku, Papua)',
      },
    ];

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18.r),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.25), width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(18.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(
                    Icons.access_time_rounded,
                    color: Color(0xFF2563EB),
                    size: 20,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    'Zona Waktu Sekolah',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Text(
              'Pilih zona waktu operasional sekolah untuk jadwal dan pencatatan jurnal.',
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const Divider(height: 24),
            Column(
              children: timezones.map((tz) {
                final code = tz['code']!;
                final label = tz['label']!;
                final desc = tz['desc']!;
                final isSelected = _selectedTimezone == code;

                return Padding(
                  padding: EdgeInsets.only(bottom: 10.h),
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedTimezone = code;
                      });
                    },
                    borderRadius: BorderRadius.circular(12.r),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14.w,
                        vertical: 12.h,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF2563EB).withValues(alpha: 0.08)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF2563EB)
                              : Theme.of(
                                  context,
                                ).dividerColor.withValues(alpha: 0.3),
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: isSelected
                                ? const Color(0xFF2563EB)
                                : Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                            size: 20.r,
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: GoogleFonts.hankenGrotesk(
                                    fontSize: 13.5.sp,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? const Color(0xFF2563EB)
                                        : Theme.of(
                                            context,
                                          ).colorScheme.onSurface,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  desc,
                                  style: TextStyle(
                                    fontSize: 11.sp,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 8.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (_isSavingTimezone || isLoading)
                    ? null
                    : () => _handleSaveTimezone(activeSchoolId),
                icon: _isSavingTimezone
                    ? SizedBox(
                        width: 18.w,
                        height: 18.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline_rounded),
                label: Text(
                  _isSavingTimezone ? 'Menyimpan...' : 'Simpan',
                  style: GoogleFonts.hankenGrotesk(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── 4. PENGATURAN SUPERVISOR / KEPALA SEKOLAH ───────────────────
  Widget _buildSupervisorCard(bool isLoading) {
    return Form(
      key: _supervisorFormKey,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18.r),
          side: BorderSide(
            color: Colors.grey.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(18.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: const Icon(
                      Icons.assignment_ind_rounded,
                      color: Color(0xFF0D9488),
                      size: 20,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      'Supervisor / Kepala Sekolah',
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10.h),
              Text(
                'Nama dan NIP Supervisor atau Kepala Sekolah yang akan otomatis tertera pada kolom tanda tangan lembar laporan cetak (PDF) jurnal mengajar guru.',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const Divider(height: 24),

              Text(
                'Nama Supervisor / Kepala Sekolah',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8.h),
              TextFormField(
                controller: _supervisorNameController,
                decoration: InputDecoration(
                  hintText: 'Contoh: Dr. H. Ahmad Dahlan, M.Pd.',
                  prefixIcon: const Icon(Icons.person_outline),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
              ),
              SizedBox(height: 16.h),

              Text(
                'NIP Supervisor / Kepala Sekolah',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8.h),
              TextFormField(
                controller: _supervisorNipController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText:
                      'Contoh: 197508151999031002 (Kosongkan jika belum ada)',
                  prefixIcon: const Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
              ),
              SizedBox(height: 18.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: (_isSavingSupervisor || isLoading)
                      ? null
                      : _handleSaveSupervisor,
                  icon: _isSavingSupervisor
                      ? SizedBox(
                          width: 18.w,
                          height: 18.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded),
                  label: Text(
                    _isSavingSupervisor ? 'Menyimpan...' : 'Simpan',
                    style: GoogleFonts.hankenGrotesk(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── 4. INTEGRASI NOTIFIKASI ORANG TUA (NOBOX.AI) ───────────────
  Widget _buildNotificationCard(
    dynamic noboxConfig,
    String? activeSchoolId,
    SettingsProvider settingsProvider,
  ) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18.r),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.25), width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(18.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: const Icon(
                    Icons.chat_outlined,
                    color: Color(0xFF16A34A),
                    size: 20,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    'Integrasi Notifikasi Orang Tua',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Text(
              'Gunakan NoBox.ai untuk mengirim notifikasi otomatis kepada orang tua/wali siswa ketika siswa tercatat tidak hadir di sekolah.',
              style: TextStyle(
                fontSize: 12.5.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const Divider(height: 24),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'API Key NoBox.ai *',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (noboxConfig != null &&
                    noboxConfig.hasApiKey &&
                    !_isEditingApiKey)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isEditingApiKey = true;
                        _isEditingAccountId = true;
                        _noboxApiKeyController.clear();
                      });
                    },
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Ganti Key'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 8.h),
            TextFormField(
              controller: _noboxApiKeyController,
              obscureText: _obscureApiKey,
              readOnly:
                  (noboxConfig != null &&
                  noboxConfig.hasApiKey &&
                  !_isEditingApiKey),
              decoration: InputDecoration(
                hintText:
                    (noboxConfig != null &&
                        noboxConfig.hasApiKey &&
                        !_isEditingApiKey)
                    ? (noboxConfig.maskedApiKey ?? '••••••••••••••••••••••••')
                    : 'Masukkan API Key NoBox.ai sekolah',
                prefixIcon: const Icon(Icons.vpn_key_rounded, size: 20),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureApiKey
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    size: 20,
                  ),
                  tooltip: _obscureApiKey
                      ? 'Tampilkan API Key'
                      : 'Sembunyikan API Key',
                  onPressed: () {
                    setState(() {
                      _obscureApiKey = !_obscureApiKey;
                    });
                  },
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
            ),
            SizedBox(height: 12.h),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Account ID / ID Akun NoBox.ai (Opsional)',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (noboxConfig != null &&
                    noboxConfig.hasApiKey &&
                    !_isEditingAccountId)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isEditingAccountId = true;
                      });
                    },
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Ganti ID'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 4.h),
            Text(
              'ID Akun WhatsApp di NoBox (kosongkan jika menggunakan akun default)',
              style: TextStyle(
                fontSize: 11.5.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 8.h),
            TextFormField(
              controller: _noboxAccountIdController,
              readOnly:
                  (noboxConfig != null &&
                  noboxConfig.hasApiKey &&
                  !_isEditingAccountId &&
                  !_isEditingApiKey),
              decoration: InputDecoration(
                hintText:
                    (noboxConfig != null &&
                        noboxConfig.hasApiKey &&
                        !_isEditingAccountId &&
                        !_isEditingApiKey)
                    ? (noboxConfig.accountId.isNotEmpty
                          ? noboxConfig.accountId
                          : 'Default (829936240919301)')
                    : 'Contoh: 829936240919301 (Kosongkan jika default)',
                prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                suffixIcon:
                    (noboxConfig != null &&
                        noboxConfig.hasApiKey &&
                        (_isEditingAccountId || _isEditingApiKey))
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        tooltip: 'Hapus ID',
                        onPressed: () {
                          _noboxAccountIdController.clear();
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
            ),
            SizedBox(height: 14.h),

            // Status Koneksi / Integrasi
            Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (noboxConfig == null || !noboxConfig.hasApiKey)
                          ? Colors.grey
                          : (noboxConfig.isConnected
                                ? const Color(0xFF16A34A)
                                : (noboxConfig.isFailed
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFB45309))),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (noboxConfig == null || !noboxConfig.hasApiKey)
                              ? 'Status: Belum Dikonfigurasi'
                              : (noboxConfig.isConnected
                                    ? 'Status: Terhubung'
                                    : (noboxConfig.isFailed
                                          ? 'Status: Gagal Terhubung'
                                          : 'Status: Belum Diuji')),
                          style: GoogleFonts.hankenGrotesk(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        if (noboxConfig != null &&
                            noboxConfig.lastTestedAt != null) ...[
                          SizedBox(height: 2.h),
                          Text(
                            'Terakhir diuji: ${AppHelper.formatDate(noboxConfig.lastTestedAt!)}',
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),

            // Action Buttons: Tes Koneksi & Simpan API Key
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        (activeSchoolId == null ||
                            noboxConfig == null ||
                            !noboxConfig.hasApiKey ||
                            settingsProvider.isTestingNobox ||
                            settingsProvider.isNoboxLoading)
                        ? null
                        : () => _handleTestNoboxConnection(activeSchoolId),
                    icon: settingsProvider.isTestingNobox
                        ? SizedBox(
                            width: 16.w,
                            height: 16.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text(
                      'Tes Koneksi',
                      style: GoogleFonts.hankenGrotesk(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed:
                        (activeSchoolId == null ||
                            settingsProvider.isNoboxLoading ||
                            settingsProvider.isTestingNobox)
                        ? null
                        : () => _handleSaveNoboxApiKey(activeSchoolId),
                    icon: settingsProvider.isNoboxLoading
                        ? SizedBox(
                            width: 16.w,
                            height: 16.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: Text(
                      'Simpan',
                      style: GoogleFonts.hankenGrotesk(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
