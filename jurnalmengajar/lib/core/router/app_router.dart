// import 'package:flutter/foundation.dart'; // Dipakai jika WebLandingScreen diaktifkan kembali
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/auth/register_screen.dart';
import '../../screens/auth/reset_password_screen.dart';
import '../../screens/auth/splash_screen.dart';
import '../../screens/about_app_screen.dart';
import '../../screens/guru/main_shell.dart';
import '../../screens/guru/detail_jadwal_screen.dart';
import '../../screens/guru/form_jurnal_screen.dart';
import '../../screens/guru/detail_jurnal_screen.dart';
import '../../screens/admin/dashboard_screen.dart';
import '../../screens/admin/approval_jurnal_screen.dart';
import '../../screens/admin/master/period_screen.dart';
import '../../screens/admin/master/subject_screen.dart';
import '../../screens/admin/master/hour_screen.dart';
import '../../screens/admin/master/class_screen.dart';
import '../../screens/admin/master/teacher_screen.dart';
import '../../screens/admin/master/user_screen.dart';
import '../../screens/admin/master/schedule_screen.dart';
import '../../screens/admin/settings_screen.dart';
import '../../screens/admin/profile_screen.dart';
import '../../screens/admin/warning_letter_list_screen.dart';
import '../../screens/guru/warning_letter_list_screen.dart';
import '../../screens/guru/statistik_screen.dart';
import '../../screens/guru/download_jurnal_screen.dart';
import '../../screens/guru/jadwal_bulan_ini_screen.dart';
import '../../screens/admin/admin_jurnal_list_screen.dart';
import '../../screens/admin/holidays_screen.dart';
import '../../screens/admin/teacher_leaves_screen.dart';
import '../../screens/admin/master/student_screen.dart';
import '../../screens/admin/master/student_promotion_screen.dart';
import '../../screens/admin/master/teacher_detail_screen.dart';
import '../../screens/admin/teacher_statistics_screen.dart';
import '../../screens/admin/class_attendance_recap_screen.dart';
import '../../screens/auth/school_expired_screen.dart';
import '../../screens/auth/no_school_screen.dart';
import '../../screens/verify_document_screen.dart';
// Temporarily disabled web landing page (kept in project for future re-enable):
// import '../../screens/web_landing_screen.dart';
import '../../widgets/swipe_back_wrapper.dart';
import '../../widgets/desktop_sidebar_shell.dart';

class AppRouter {
  static final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

  /// Lokasi route aktif, dipakai untuk membatasi notifikasi tertentu ke layar tertentu.
  static final ValueNotifier<String> currentLocation = ValueNotifier<String>('/');

  static CustomTransitionPage<void> _buildCustomTransition(
    BuildContext context,
    GoRouterState state,
    Widget child,
  ) {
    return CustomTransitionPage<void>(
      key: state.pageKey,
      child: SwipeBackWrapper(enableSwipe: false, child: child),
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final fadeAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        final slideAnimation =
            Tween<Offset>(
              begin: const Offset(0, 0.05),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            );
        return FadeTransition(
          opacity: fadeAnimation,
          child: SlideTransition(position: slideAnimation, child: child),
        );
      },
    );
  }

  static GoRouter router(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    return GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/',
      refreshListenable: authProvider,
      redirect: (context, state) {
        if (state.matchedLocation.startsWith('/verify')) {
          return null;
        }
        final isInitialized = authProvider.initialized;
        final isLoggedIn = authProvider.isAuthenticated;
        final isSplash = state.matchedLocation == '/splash';
        final isResetPasswordRoute = state.matchedLocation == '/reset-password';
        final isRecoveryMode =
            authProvider.isRecoveryMode ||
            state.uri.queryParameters['type'] == 'recovery' ||
            state.uri.queryParameters.containsKey('access_token') ||
            state.uri.fragment.contains('type=recovery') ||
            state.uri.fragment.contains('access_token=');
        final isAuthRoute =
            state.matchedLocation == '/login' ||
            state.matchedLocation == '/register' ||
            state.matchedLocation == '/login-callback' ||
            state.matchedLocation == '/' ||
            isSplash ||
            isResetPasswordRoute;

        // While auth is still initializing, let the current route wait safely without redirection
        if (!isInitialized) return null;

        if (isRecoveryMode) {
          if (state.matchedLocation != '/reset-password') {
            return '/reset-password';
          }
          return null;
        }

        if (!isLoggedIn) {
          if (!isAuthRoute) {
            return '/login';
          }
          return null;
        }

        // Check if school is expired/deleted
        if (authProvider.isSchoolExpired) {
          if (state.matchedLocation != '/school-expired') {
            return '/school-expired';
          }
          return null;
        } else {
          if (state.matchedLocation == '/school-expired') {
            final user = authProvider.currentUser;
            if (user != null) {
              return user.role == 'admin'
                  ? '/admin/dashboard'
                  : '/guru/dashboard';
            }
            return '/login';
          }
        }

        final user = authProvider.currentUser;
        if (user == null) return '/login';

        // Check if non-admin-asli user has no active school (jobless / empty account)
        final hasActiveSchool = authProvider.hasActiveSchool;
        if (!authProvider.isAdminAsli && !hasActiveSchool) {
          if (state.matchedLocation != '/no-school') {
            return '/no-school';
          }
          return null;
        } else if (state.matchedLocation == '/no-school') {
          return authProvider.isAdminAsli
              ? '/admin/dashboard'
              : '/guru/dashboard';
        }

        final effectiveRole = authProvider.activeRole.isNotEmpty
            ? authProvider.activeRole
            : user.role;

        if (isAuthRoute && !isRecoveryMode) {
          if (effectiveRole == 'admin') {
            return '/admin/dashboard';
          } else {
            return '/guru/dashboard';
          }
        }

        if (effectiveRole != 'admin' && effectiveRole != 'guru') {
          return '/login';
        }

        if (state.matchedLocation.startsWith('/admin') &&
            effectiveRole != 'admin') {
          return '/guru/dashboard';
        }

        if (state.matchedLocation.startsWith('/guru') &&
            effectiveRole != 'guru') {
          return '/admin/dashboard';
        }

        return null;
      },
      routes: [
        // Root / Callback Routes
        GoRoute(
          path: '/',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            // Sementara dinonaktifkan agar web langsung ke alur Splash -> Login seperti sebelumnya.
            // Untuk mengaktifkan kembali: kIsWeb ? const WebLandingScreen() : const SplashScreen(),
            const SplashScreen(),
          ),
        ),
        GoRoute(
          path: '/verify/:token',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            VerifyDocumentScreen(
              token: state.pathParameters['token'] ?? '',
            ),
          ),
        ),
        GoRoute(
          path: '/login-callback',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            const Scaffold(body: Center(child: CircularProgressIndicator())),
          ),
        ),
        GoRoute(
          path: '/splash',
          pageBuilder: (context, state) =>
              _buildCustomTransition(context, state, const SplashScreen()),
        ),
        GoRoute(
          path: '/login',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            const LoginScreen(),
          ),
        ),
        GoRoute(
          path: '/register',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            const RegisterScreen(),
          ),
        ),
        GoRoute(
          path: '/reset-password',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            ResetPasswordScreen(queryParameters: state.uri.queryParameters),
          ),
        ),
        GoRoute(
          path: '/school-expired',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            const SchoolExpiredScreen(),
          ),
        ),
        GoRoute(
          path: '/no-school',
          pageBuilder: (context, state) => _buildCustomTransition(
            context,
            state,
            const NoSchoolScreen(),
          ),
        ),

        // ── Shell aplikasi ───────────────────────────────────────────────────────
        // Semua halaman aplikasi (admin, guru, tentang) berada di dalam
        // ShellRoute. Pada web desktop sidebar menu dikunci di kiri; karena
        // posisinya di dalam Navigator, navigasi dan dialog dari sidebar tetap
        // bekerja normal dan halaman hasil push tidak menutupi sidebar.
        ShellRoute(
          builder: (context, state, child) => DesktopSidebarShell(
            currentRoute: state.uri.hasQuery
                ? state.uri.toString()
                : state.uri.path,
            child: child,
          ),
          routes: [
            GoRoute(
              path: '/about',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AboutAppScreen(),
              ),
            ),

            // Guru Module
            GoRoute(
              path: '/guru/dashboard',
              pageBuilder: (context, state) {
                final tabStr = state.uri.queryParameters['tab'];
                final initialIndex = tabStr != null
                    ? int.tryParse(tabStr)
                    : null;
                return _buildCustomTransition(
                  context,
                  state,
                  GuruMainShell(initialIndex: initialIndex),
                );
              },
            ),
            GoRoute(
              path: '/guru/schedule/:id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildCustomTransition(
                  context,
                  state,
                  DetailJadwalScreen(scheduleId: id),
                );
              },
            ),
            GoRoute(
              path: '/guru/journal-form',
              pageBuilder: (context, state) {
                final scheduleId =
                    state.uri.queryParameters['scheduleId'] ?? '';
                final dateStr = state.uri.queryParameters['date'];
                final journalId = state.uri.queryParameters['journalId'];
                return _buildCustomTransition(
                  context,
                  state,
                  FormJurnalScreen(
                    scheduleId: scheduleId,
                    dateStr: dateStr,
                    journalId: journalId,
                  ),
                );
              },
            ),
            GoRoute(
              path: '/guru/journal/:id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildCustomTransition(
                  context,
                  state,
                  DetailJurnalScreen(journalId: id),
                );
              },
            ),
            GoRoute(
              path: '/guru/warning-letters',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruWarningLetterListScreen(),
              ),
            ),
            GoRoute(
              path: '/guru/download-jurnal',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruDownloadJurnalScreen(),
              ),
            ),
            GoRoute(
              path: '/guru/jadwal-bulan-ini',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruJadwalBulanIniScreen(),
              ),
            ),
            GoRoute(
              path: '/guru/statistik',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruStatistikScreen(),
              ),
            ),
            GoRoute(
              path: '/guru/statistics',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruStatistikScreen(),
              ),
            ),
            GoRoute(
              path: '/guru/profile',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruMainShell(initialIndex: 3),
              ),
            ),
            GoRoute(
              path: '/guru/profil',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruMainShell(initialIndex: 3),
              ),
            ),
            GoRoute(
              path: '/guru/jadwal',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruMainShell(initialIndex: 1),
              ),
            ),
            GoRoute(
              path: '/guru/jurnal',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const GuruMainShell(initialIndex: 2),
              ),
            ),

            // Admin Module
            GoRoute(
              path: '/admin/dashboard',
              pageBuilder: (context, state) {
                final teacherId = state.uri.queryParameters['teacherId'];
                return _buildCustomTransition(
                  context,
                  state,
                  AdminDashboardScreen(selectedTeacherId: teacherId),
                );
              },
            ),
            GoRoute(
              path: '/admin/approvals',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const ApprovalJurnalScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/journals',
              pageBuilder: (context, state) {
                final tab =
                    int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
                final date = DateTime.tryParse(
                  state.uri.queryParameters['date'] ?? '',
                );
                final teacherId = state.uri.queryParameters['teacher'];
                return _buildCustomTransition(
                  context,
                  state,
                  AdminJurnalListScreen(
                    initialTabIndex: tab,
                    initialDate: date,
                    initialTeacherId: teacherId,
                  ),
                );
              },
            ),
            GoRoute(
              path: '/admin/journal/:id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildCustomTransition(
                  context,
                  state,
                  DetailJurnalScreen(journalId: id),
                );
              },
            ),
            GoRoute(
              path: '/admin/schedule/:id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildCustomTransition(
                  context,
                  state,
                  DetailJadwalScreen(scheduleId: id),
                );
              },
            ),
            GoRoute(
              path: '/admin/warning-letters',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminWarningLetterListScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/teacher-statistics',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminTeacherStatisticsScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/class-attendance-recap',
              pageBuilder: (context, state) {
                final classId = state.uri.queryParameters['classId'];
                return _buildCustomTransition(
                  context,
                  state,
                  AdminClassAttendanceRecapScreen(initialClassId: classId),
                );
              },
            ),
            GoRoute(
              path: '/admin/attendance-recap',
              pageBuilder: (context, state) {
                final classId = state.uri.queryParameters['classId'];
                return _buildCustomTransition(
                  context,
                  state,
                  AdminClassAttendanceRecapScreen(initialClassId: classId),
                );
              },
            ),
            GoRoute(
              path: '/admin/master-data/periods',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterPeriodScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/subjects',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterSubjectScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/hours',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterHourScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/classes',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterClassScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/classes/:classId/students',
              pageBuilder: (context, state) {
                final classId = state.pathParameters['classId']!;
                return _buildCustomTransition(
                  context,
                  state,
                  MasterStudentScreen(classId: classId),
                );
              },
            ),
            GoRoute(
              path: '/admin/master-data/student-promotions',
              pageBuilder: (context, state) {
                final classId = state.uri.queryParameters['classId'];
                return _buildCustomTransition(
                  context,
                  state,
                  StudentPromotionScreen(initialClassId: classId),
                );
              },
            ),
            GoRoute(
              path: '/admin/master-data/teachers',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterTeacherScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/teachers/:teacherId',
              pageBuilder: (context, state) {
                final teacherId = state.pathParameters['teacherId']!;
                return _buildCustomTransition(
                  context,
                  state,
                  TeacherDetailScreen(teacherId: teacherId),
                );
              },
            ),
            GoRoute(
              path: '/admin/schedules',
              pageBuilder: (context, state) {
                final date = DateTime.tryParse(
                  state.uri.queryParameters['date'] ?? '',
                );
                final teacherId = state.uri.queryParameters['teacher'];
                return _buildCustomTransition(
                  context,
                  state,
                  MasterScheduleScreen(
                    initialDate: date,
                    initialTeacherId: teacherId,
                  ),
                );
              },
            ),
            GoRoute(
              path: '/admin/settings',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminSettingsScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/holidays',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminHolidaysScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/teacher-leaves',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminTeacherLeavesScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/master-data/users',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const MasterUserScreen(),
              ),
            ),
            GoRoute(
              path: '/admin/profile',
              pageBuilder: (context, state) => _buildCustomTransition(
                context,
                state,
                const AdminProfileScreen(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
