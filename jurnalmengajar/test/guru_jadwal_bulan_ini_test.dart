import 'package:jurnalmengajar/models/student_academic_history_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:jurnalmengajar/core/theme/app_theme.dart';
import 'package:jurnalmengajar/models/class_model.dart';
import 'package:jurnalmengajar/models/hour_model.dart';
import 'package:jurnalmengajar/models/journal_model.dart';
import 'package:jurnalmengajar/models/period_model.dart';
import 'package:jurnalmengajar/models/schedule_model.dart';
import 'package:jurnalmengajar/models/student_model.dart';
import 'package:jurnalmengajar/models/subject_model.dart';
import 'package:jurnalmengajar/models/teacher_model.dart';
import 'package:jurnalmengajar/models/user_model.dart';
import 'package:jurnalmengajar/providers/auth_provider.dart';
import 'package:jurnalmengajar/providers/journal_provider.dart';
import 'package:jurnalmengajar/providers/master_data_provider.dart';
import 'package:jurnalmengajar/providers/schedule_provider.dart';
import 'package:jurnalmengajar/repositories/auth_repository.dart';
import 'package:jurnalmengajar/repositories/class_repository.dart';
import 'package:jurnalmengajar/repositories/hour_repository.dart';
import 'package:jurnalmengajar/repositories/journal_repository.dart';
import 'package:jurnalmengajar/repositories/period_repository.dart';
import 'package:jurnalmengajar/repositories/schedule_repository.dart';
import 'package:jurnalmengajar/repositories/student_repository.dart';
import 'package:jurnalmengajar/repositories/subject_repository.dart';
import 'package:jurnalmengajar/repositories/teacher_repository.dart';
import 'package:jurnalmengajar/screens/guru/jadwal_bulan_ini_screen.dart';
import 'package:jurnalmengajar/widgets/guru_drawer.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAuthRepo implements AuthRepository {
  @override
  Future<UserModel?> getCurrentUser() async => null;
  @override
  Future<UserModel> login(String email, String password) async =>
      throw UnimplementedError();
  @override
  Future<UserModel> loginWithGoogle() async => throw UnimplementedError();
  @override
  Future<void> logout() async {}
  @override
  Future<void> register(UserModel user, String password) async {}
  @override
  Future<void> resetPassword(String email) async {}
  @override
  Future<void> updatePassword(String newPassword) async {}
  @override
  Future<void> changeEmail(String newEmail) async {}
  @override
  Future<UserModel> updateProfile(UserModel user) async => user;
  @override
  Future<void> updateFcmToken(String userId, String token) async {}
  @override
  Future<List<UserModel>> getAllUsers([String? schoolId]) async => [];
  @override
  Future<void> updateUserRole(
    String userId,
    String role, [
    String? schoolId,
  ]) async {}
  @override
  Future<void> deleteAccount(String userId) async {}
  @override
  Future<void> requestExitFromSchool(
    String membershipId, {
    String? schoolId,
    String? role,
    String? userId,
  }) async {}
  @override
  Future<void> cancelExitRequest(
    String membershipId, {
    String? schoolId,
    String? role,
    String? userId,
  }) async {}
  @override
  Future<List<Map<String, dynamic>>> getPendingExitRequests(
    String schoolId,
  ) async => [];
  @override
  Future<List<UserModel>> getAllUsersForSchool(String schoolId) async => [];
  @override
  Future<void> approveExitRequest(String membershipId) async {}
  @override
  Future<void> rejectExitRequest(String membershipId) async {}
  @override
  Future<void> rejectJoinRequest(String userId, String schoolId) async {}
  @override
  Future<void> leaveSchool({
    required String schoolId,
    required String userId,
    String? membershipId,
  }) async {}
}

class FakePeriodRepo implements PeriodRepository {
  @override
  Future<List<PeriodModel>> getAll([String? schoolId]) async => [];
  @override
  Future<void> create(PeriodModel period) async {}
  @override
  Future<void> update(PeriodModel period) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}


}

class FakeSubjectRepo implements SubjectRepository {
  @override
  Future<List<SubjectModel>> getAll([String? schoolId]) async => [];
  @override
  Future<void> create(SubjectModel subject) async {}
  @override
  Future<void> update(SubjectModel subject) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class FakeHourRepo implements HourRepository {
  @override
  Future<List<HourModel>> getAll([String? schoolId]) async => [];
  @override
  Future<void> create(HourModel hour) async {}
  @override
  Future<void> update(HourModel hour) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class FakeClassRepo implements ClassRepository {
  @override
  Future<List<ClassModel>> getAll([String? schoolId]) async => [];
  @override
  Future<void> create(ClassModel classModel) async {}
  @override
  Future<void> update(ClassModel classModel) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class FakeTeacherRepo implements TeacherRepository {
  @override
  Future<List<TeacherModel>> getAll() async => [];
  @override
  Future<List<TeacherModel>> getAllForSchool(String schoolId) async => [];
  @override
  Future<void> create(TeacherModel teacher) async {}
  @override
  Future<void> update(TeacherModel teacher) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class FakeStudentRepo implements StudentRepository {
  @override
  Future<List<StudentAcademicHistoryModel>> getStudentHistories(String studentId) async => [];
  @override
  Future<Map<String, dynamic>> processPromotions({
    required String schoolId,
    required String sourcePeriodId,
    required String sourceClassId,
    String? targetPeriodId,
    String? targetClassId,
    required List<Map<String, dynamic>> items,
    DateTime? transferDate,
  }) async => {'success': true};

  @override
  Future<List<StudentModel>> getAllByClass(String classId) async => [];
  @override
  Future<void> create(StudentModel student) async {}
  @override
  Future<void> update(StudentModel student) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class FakeJournalRepo implements JournalRepository {
  final List<JournalModel> journals = [];
  @override
  Future<List<JournalModel>> getAll([String? schoolId]) async =>
      List.from(journals);
  @override
  Future<List<JournalModel>> getJournalsForTeacher(String teacherId) async =>
      journals.where((j) => j.teacherId == teacherId).toList();
  @override
  Future<JournalModel?> getJournalForSchedule(
    String scheduleId, {
    DateTime? date,
  }) async => null;
  @override
  Future<void> create(JournalModel journal) async => journals.add(journal);
  @override
  Future<void> update(JournalModel journal) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
  @override
  Future<void> verifyJournal(
    String journalId,
    String status, {
    String? rejectionNote,
  }) async {}
}

class FakeScheduleRepo implements ScheduleRepository {
  final List<ScheduleModel> schedules = [];
  @override
  Future<List<ScheduleModel>> getAll([String? schoolId]) async =>
      List.from(schedules);
  @override
  Future<List<ScheduleModel>> getSchedulesForTeacher(
    String teacherId, {
    DateTime? date,
  }) async => List.from(schedules);
  @override
  Future<void> create(ScheduleModel schedule) async {}
  @override
  Future<void> createMultiple(List<ScheduleModel> models) async {}
  @override
  Future<void> update(ScheduleModel schedule) async {}
  @override
  Future<void> delete(String id) async {}
  @override
  Future<void> deleteMultiple(List<String> ids) async {}
}

class MockAuthProvider extends AuthProvider {
  final UserModel? _mockUser;
  MockAuthProvider(this._mockUser) : super(authRepository: FakeAuthRepo());
  @override
  UserModel? get currentUser => _mockUser;
  @override
  String? get activeSchoolId => _mockUser?.schoolId;
  @override
  String get activeSchoolName => _mockUser?.schoolName ?? 'SMK Test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('GuruDrawer does not contain Jadwal Bulan Ini (not on sidebar)', (
    tester,
  ) async {
    final user = UserModel(
      id: 'teacher-1',
      email: 'guru@test.com',
      fullName: 'Guru Test',
      role: 'guru',
      schoolId: 'school-1',
      schoolName: 'SMK Test',
    );
    final authProvider = MockAuthProvider(user);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) =>
              const MaterialApp(home: Scaffold(drawer: GuruDrawer())),
        ),
      ),
    );

    // Verify 'Jadwal Bulan Ini' is NOT an item on the sidebar
    expect(find.text('Jadwal Bulan Ini'), findsNothing);
  });

  testWidgets(
    'GuruJadwalBulanIniScreen renders all schedules (filled & unfilled) and allows filtering',
    (tester) async {
      final origOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        if (!details.toString().contains('overflowed by')) {
          origOnError?.call(details);
        }
      };
      addTearDown(() {
        FlutterError.onError = origOnError;
      });

      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;

      final user = UserModel(
        id: 'teacher-1',
        email: 'guru@test.com',
        fullName: 'Guru Test',
        role: 'guru',
        schoolId: 'school-1',
        schoolName: 'SMK Test',
      );

      final teacher = TeacherModel(
        id: 'teacher-1',
        name: 'Guru Test',
        position: 'Guru Pengajar',
        address: '',
        phoneNumber: '',
        email: 'guru@test.com',
      );

      final testClass = ClassModel(
        id: 'class-1',
        name: 'X RPL 1',
        periodId: 'period-1',
        studentCount: 30,
      );
      final testSubject = SubjectModel(
        id: 'sub-1',
        name: 'Pemrograman Web',
        isActive: true,
      );

      final today = DateTime.now();
      final thisMonthDate1 = DateTime(today.year, today.month, today.day > 1 ? 1 : 1);
      final thisMonthDate2 = DateTime(today.year, today.month, today.day > 1 ? today.day : 1);

      // Schedule 1: Will be filled with a journal
      final schedule1 = ScheduleModel(
        id: 'sch-1',
        classId: 'class-1',
        subjectId: 'sub-1',
        periodId: 'period-1',
        teacherId: 'teacher-1',
        teachingHour: 1,
        date: thisMonthDate1,
        isActive: true,
        schoolId: 'school-1',
      );

      // Schedule 2: Will be unfilled
      final schedule2 = ScheduleModel(
        id: 'sch-2',
        classId: 'class-1',
        subjectId: 'sub-1',
        periodId: 'period-1',
        teacherId: 'teacher-1',
        teachingHour: 2,
        date: thisMonthDate2,
        isActive: true,
        schoolId: 'school-1',
      );

      // Matching journal for schedule1
      final journal1 = JournalModel(
        id: 'j-1',
        teacherId: 'teacher-1',
        classId: 'class-1',
        subjectId: 'sub-1',
        scheduleId: 'sch-1',
        date: thisMonthDate1,
        teachingHour: 1,
        material: 'HTML Basics',
        status: 'verified',
        schoolId: 'school-1',
      );

      final authProvider = MockAuthProvider(user);

      final journalRepo = FakeJournalRepo();
      journalRepo.journals.add(journal1);
      final journalProvider = JournalProvider(journalRepository: journalRepo);

      final masterProvider = MasterDataProvider(
        periodRepository: FakePeriodRepo(),
        subjectRepository: FakeSubjectRepo(),
        hourRepository: FakeHourRepo(),
        classRepository: FakeClassRepo(),
        teacherRepository: FakeTeacherRepo(),
        studentRepository: FakeStudentRepo(),
      );
      masterProvider.teachers.add(teacher);
      masterProvider.classes.add(testClass);
      masterProvider.subjects.add(testSubject);

      final scheduleRepo = FakeScheduleRepo()
        ..schedules.addAll([schedule1, schedule2]);
      final scheduleProvider = ScheduleProvider(
        scheduleRepository: scheduleRepo,
      );
      scheduleProvider.cachedTeacherSchedules.addAll([schedule1, schedule2]);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<JournalProvider>.value(
              value: journalProvider,
            ),
            ChangeNotifierProvider<MasterDataProvider>.value(
              value: masterProvider,
            ),
            ChangeNotifierProvider<ScheduleProvider>.value(
              value: scheduleProvider,
            ),
          ],
          child: ScreenUtilInit(
            designSize: const Size(360, 690),
            minTextAdapt: true,
            splitScreenMode: true,
            builder: (context, child) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: const GuruJadwalBulanIniScreen(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify AppBar Title
      expect(find.text('Jadwal Mengajar'), findsOneWidget);

      // Verify Summary Cards
      expect(find.text('Jadwal'), findsOneWidget);
      expect(find.text('Belum Diisi'), findsOneWidget);
      expect(find.text('Sudah Terisi'), findsOneWidget);

      // Total should be 2 schedules
      expect(find.text('2'), findsWidgets);

      // By default, "Belum Diisi" filter is active
      expect(find.text('Semua'), findsNothing);
      final belumDiisiFilter = find.text('Belum Diisi (1)');
      final sudahTerisiFilter = find.text('Sudah Terisi (1)');
      expect(belumDiisiFilter, findsOneWidget);
      expect(sudahTerisiFilter, findsOneWidget);

      // Only the unfilled item is shown with action "Isi"
      expect(find.text('Isi'), findsOneWidget);
      expect(find.text('Lihat'), findsNothing);
      expect(find.text('Pemrograman Web'), findsWidgets);

      // Tap "Sudah Terisi" filter chip
      await tester.ensureVisible(sudahTerisiFilter);
      await tester.tap(sudahTerisiFilter);
      await tester.pumpAndSettle();

      // Now only the filled card should be visible with action "Lihat"
      expect(find.text('Lihat'), findsOneWidget);
      expect(find.text('Isi'), findsNothing);

      // Tap back to "Belum Diisi" filter chip
      await tester.ensureVisible(belumDiisiFilter);
      await tester.tap(belumDiisiFilter);
      await tester.pumpAndSettle();

      // Now unfilled card is visible again
      expect(find.text('Isi'), findsOneWidget);
      expect(find.text('Lihat'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
