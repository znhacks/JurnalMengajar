import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Supabase Repositories
import 'repositories/supabase_auth_repository.dart';
import 'repositories/supabase_period_repository.dart';
import 'repositories/supabase_subject_repository.dart';
import 'repositories/supabase_hour_repository.dart';
import 'repositories/supabase_class_repository.dart';
import 'repositories/supabase_teacher_repository.dart';
import 'repositories/supabase_schedule_repository.dart';
import 'repositories/supabase_journal_repository.dart';
import 'repositories/supabase_settings_repository.dart';
import 'repositories/supabase_warning_letter_repository.dart';
import 'repositories/supabase_student_repository.dart';
import 'repositories/supabase_school_repository.dart';

// Providers
import 'providers/auth_provider.dart';
import 'providers/master_data_provider.dart';
import 'providers/schedule_provider.dart';
import 'providers/journal_provider.dart';
import 'providers/holiday_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/warning_letter_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/teacher_leave_provider.dart';

// Router & Theme
import 'core/config/supabase_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'widgets/web_navigation_shortcut_wrapper.dart';
import 'widgets/offline_indicator_wrapper.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'services/fcm_service.dart';
import 'core/services/sync_queue_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    if (kDebugMode) {
      debugPrint('[FlutterError] ${details.exceptionAsString()}');
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    if (kDebugMode) {
      debugPrint('[UnhandledError] $error');
      debugPrintStack(stackTrace: stack);
    }
    return true;
  };
  usePathUrlStrategy();
  GoRouter.optionURLReflectsImperativeAPIs = true;

  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase init info: $e');
  }

  await initializeDateFormatting('id_ID', null);

  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.publishableKey,
  );
  debugPrint('[Supabase] Active Environment: ${SupabaseConfig.activeEnvironmentName}');

  final supabaseClient = Supabase.instance.client;

  // Instantiating Supabase repositories
  final authRepo = SupabaseAuthRepository(supabaseClient);
  final periodRepo = SupabasePeriodRepository(supabaseClient);
  final subjectRepo = SupabaseSubjectRepository(supabaseClient);
  final hourRepo = SupabaseHourRepository(supabaseClient);
  final classRepo = SupabaseClassRepository(supabaseClient);
  final teacherRepo = SupabaseTeacherRepository(supabaseClient);
  final scheduleRepo = SupabaseScheduleRepository(supabaseClient);
  final journalRepo = SupabaseJournalRepository(supabaseClient);
  final settingsRepo = SupabaseSettingsRepository(supabaseClient);
  final warningRepo = SupabaseWarningLetterRepository(supabaseClient);
  final studentRepo = SupabaseStudentRepository(supabaseClient);
  final schoolRepo = SupabaseSchoolRepository(supabaseClient);

  // Hidrasi identitas dari cache lokal sebelum frame pertama. Dengan begitu
  // sidebar web desktop langsung menampilkan nama/foto/peran/sekolah yang
  // benar saat refresh, tanpa placeholder "Guru Pengajar" + avatar kuning.
  final authProvider = await AuthProvider.restoreCachedSession(
    authRepository: authRepo,
    sessionUserId: supabaseClient.auth.currentSession?.user.id,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider(
          create: (_) => MasterDataProvider(
            periodRepository: periodRepo,
            subjectRepository: subjectRepo,
            hourRepository: hourRepo,
            classRepository: classRepo,
            teacherRepository: teacherRepo,
            studentRepository: studentRepo,
            schoolRepository: schoolRepo,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => ScheduleProvider(scheduleRepository: scheduleRepo),
        ),
        ChangeNotifierProvider(
          create: (_) => JournalProvider(journalRepository: journalRepo),
        ),
        ChangeNotifierProvider(create: (_) => HolidayProvider()),
        ChangeNotifierProvider(create: (_) => TeacherLeaveProvider()),
        ChangeNotifierProvider(
          create: (_) => SettingsProvider(settingsRepository: settingsRepo),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              WarningLetterProvider(warningLetterRepository: warningRepo),
        ),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: const JurnalMengajarApp(),
    ),
  );
}

class JurnalMengajarApp extends StatefulWidget {
  const JurnalMengajarApp({super.key});

  @override
  State<JurnalMengajarApp> createState() => _JurnalMengajarAppState();
}

class _JurnalMengajarAppState extends State<JurnalMengajarApp> {
  late final GoRouter _router;
  AuthProvider? _authProvider;
  String? _lastAuthUserId;

  @override
  void initState() {
    super.initState();
    _router = AppRouter.router(context);
    _syncCurrentLocation();
    _router.routerDelegate.addListener(_syncCurrentLocation);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      _authProvider = authProvider;
      _lastAuthUserId = authProvider.currentUser?.id;
      authProvider.addListener(_handleAuthStateChange);
      FcmService().initialize(
        authProvider: authProvider,
        onNavigate: (route) {
          _router.push(route);
        },
        context: context,
      );
    });
  }

  void _syncCurrentLocation() {
    AppRouter.currentLocation.value =
        _router.routerDelegate.currentConfiguration.uri.path;
  }

  void _handleAuthStateChange() {
    if (!mounted) return;
    final currentUserId = _authProvider?.currentUser?.id;
    if (currentUserId == _lastAuthUserId) return;

    final prevUserId = _lastAuthUserId;
    _lastAuthUserId = currentUserId;

    // Bersihkan cache provider saat logout atau berganti ke user lain
    // agar data jadwal/jurnal akun sebelumnya tidak bocor ke akun baru.
    if (currentUserId == null || prevUserId != null) {
      Provider.of<ScheduleProvider>(context, listen: false).reset();
      Provider.of<JournalProvider>(context, listen: false).reset();
      SyncQueueService.instance.clearQueue();
    }
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_syncCurrentLocation);
    _authProvider?.removeListener(_handleAuthStateChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Wrap with ScreenUtilInit for fully responsive UI sizes across different screens
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;

        final Size designSize;
        if (width < 600) {
          // HP / Mobile Phone: preserve exact original mobile canvas
          designSize = const Size(360, 690);
        } else if (width < 1024) {
          // Tablet (Web & Native): use tablet-proportional canvas
          final isPortrait = height >= width;
          designSize = isPortrait
              ? const Size(768, 1024)
              : const Size(1024, 768);
        } else {
          // Laptop / Desktop PC: preserve exact desktop canvas
          designSize = kIsWeb ? const Size(1280, 800) : Size(width, height);
        }

        return ScreenUtilInit(
          designSize: designSize,
          minTextAdapt: true,
          splitScreenMode: true,
          fontSizeResolver: (fontSize, instance) {
            // Guardrail: Never allow font size to scale below 1.0 (designed size)
            // preventing microscopic text on tablets while keeping phone and laptop scaling intact
            final scale = instance.scaleText;
            final effectiveScale = scale < 1.0 ? 1.0 : scale;
            return fontSize * effectiveScale;
          },
          builder: (context, child) {
            final themeProvider = Provider.of<ThemeProvider>(context);
            return MaterialApp.router(
              title: 'Jurnal Mengajar',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeProvider.themeMode,
              // Injecting GoRouter table
              routerConfig: _router,
              builder: (context, child) {
                Widget content = child ?? const SizedBox.shrink();
                // Web mobile browsers often report bottom inset as 0 while the
                // gesture bar / URL bar still covers the lowest pixels, making
                // footers look cut off on narrow (mobile-view) widths. Guarantee
                // a small breathing room for every SafeArea without touching
                // any screen logic.
                if (kIsWeb) {
                  final media = MediaQuery.of(context);
                  const minBottomInset = 24.0;
                  if (media.padding.bottom < minBottomInset) {
                    content = MediaQuery(
                      data: media.copyWith(
                        padding: media.padding.copyWith(bottom: minBottomInset),
                        viewPadding: EdgeInsets.only(
                          left: media.viewPadding.left,
                          top: media.viewPadding.top,
                          right: media.viewPadding.right,
                          bottom: math.max(
                            media.viewPadding.bottom,
                            minBottomInset,
                          ),
                        ),
                      ),
                      child: content,
                    );
                  }
                }
                return WebNavigationShortcutWrapper(
                  router: _router,
                  child: OfflineIndicatorWrapper(child: content),
                );
              },
            );
          },
        );
      },
    );
  }
}

//tes
