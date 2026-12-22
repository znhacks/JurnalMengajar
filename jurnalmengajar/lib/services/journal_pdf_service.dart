import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/journal_model.dart';
import '../models/teacher_model.dart';
import '../models/class_model.dart';
import '../models/subject_model.dart';
import '../models/school_model.dart';
import '../models/schedule_model.dart';
import '../models/class_attendance_recap_model.dart';
import '../core/config/app_links_config.dart';
import '../core/utils/helper.dart';
import 'report_verification_service.dart';

class JournalPdfService {
  static Future<pw.ImageProvider?> _loadSchoolLogo(
    SchoolModel? school,
    Future<pw.ImageProvider?> Function(String url)? logoImageLoader,
  ) async {
    final rawUrl = school?.logoUrl?.trim();
    if (rawUrl == null || rawUrl.isEmpty) return null;
    try {
      if (logoImageLoader != null) {
        return await logoImageLoader(rawUrl);
      }
      return await networkImage(rawUrl).timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  /// Generates a PDF byte array for teaching journals report tailored for supervisors.
  static Future<Uint8List> generateJournalReportPdf({
    required TeacherModel teacher,
    required List<JournalModel> journals,
    required DateTime startDate,
    required DateTime endDate,
    required List<ClassModel> classes,
    required List<SubjectModel> subjects,
    SchoolModel? school,
    String? supervisorName,
    String? supervisorNip,
    String? teacherNip,
    String statusFilter = 'all',
    String? selectedClassName,
    String? selectedSubjectName,
    String schoolName = 'Jurnal Mengajar Guru',
    List<ScheduleModel>? schedules,
    @visibleForTesting
    Future<pw.ImageProvider?> Function(String url)? logoImageLoader,
    @visibleForTesting pw.Font? regularFontOverride,
    @visibleForTesting pw.Font? boldFontOverride,
    @visibleForTesting bool compress = true,
  }) async {
    final pdf = pw.Document(compress: compress);

    // Fetch logo if available
    final logoImage = await _loadSchoolLogo(school, logoImageLoader);

    // Setup Indonesian Date Formatters
    final dateFormat = DateFormat('dd-MM-yyyy');
    final periodDateFormat = DateFormat('dd-MM-yyyy');
    final fullDateFormat = DateFormat('d MMMM yyyy', 'id_ID');
    final printDateStr = fullDateFormat.format(AppHelper.nowInTimezone(school?.timezone));
    final periodStr =
        '${periodDateFormat.format(startDate)} - ${periodDateFormat.format(endDate)}';

    // Map helpers for quick lookups
    final classMap = {for (var c in classes) c.id: c.name};
    final subjectMap = {for (var s in subjects) s.id: s.name};

    // Calculate Summary Statistics
    final totalJournals = journals.length;
    final verifiedCount = journals
        .where((j) => j.status == 'verified' || j.status == 'approved')
        .length;
    final pendingCount = journals.where((j) => j.status == 'pending').length;
    final totalSick = journals.fold<int>(0, (sum, j) => sum + j.sickCount);
    final totalPermission = journals.fold<int>(
      0,
      (sum, j) => sum + j.permissionCount,
    );
    final totalAlpha = journals.fold<int>(0, (sum, j) => sum + j.alphaCount);
    final effectiveSupervisor =
        (supervisorName != null && supervisorName.isNotEmpty)
        ? supervisorName
        : (school?.supervisorName ?? school?.headmasterName);
    final verificationToken =
        await ReportVerificationService.createVerification(
          reportType: 'teacher_journal',
          schoolId: school?.id,
          schoolName: (school?.name != null && school!.name.isNotEmpty)
              ? school.name
              : schoolName,
          teacherId: teacher.id,
          teacherName: teacher.name,
          signerName: effectiveSupervisor,
          periodLabel: periodStr,
          totalJournals: totalJournals,
          verifiedCount: verifiedCount,
        );
    final qrVerifyUrl = AppLinksConfig.buildVerificationUrl(verificationToken);

    // Font setup using Printing Google Fonts for clean Indonesian typography
    final ttfRegular =
        regularFontOverride ?? await PdfGoogleFonts.interRegular();
    final ttfBold = boldFontOverride ?? await PdfGoogleFonts.interBold();

    final theme = pw.ThemeData.withFont(base: ttfRegular, bold: ttfBold);

    // Add Page to Document (Landscape mode for spacious table columns)
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        orientation: pw.PageOrientation.landscape,
        margin: const pw.EdgeInsets.all(28),
        theme: theme,
        header: (pw.Context context) => _buildHeader(
          school: school,
          schoolName: schoolName,
          periodStr: periodStr,
          ttfBold: ttfBold,
          ttfRegular: ttfRegular,
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          logoImage: logoImage,
        ),
        footer: (pw.Context context) =>
            _buildFooter(context: context, ttfRegular: ttfRegular),
        build: (pw.Context context) {
          return [
            pw.SizedBox(height: 8),

            // Document Title
            pw.Center(
              child: pw.Text(
                'LAPORAN JURNAL MENGAJAR',
                style: pw.TextStyle(
                  font: ttfBold,
                  fontSize: 12,
                  color: PdfColors.black,
                  decoration: pw.TextDecoration.underline,
                ),
              ),
            ),
            pw.Center(
              child: pw.Text(
                'Periode Tanggal: $periodStr',
                style: pw.TextStyle(
                  font: ttfRegular,
                  fontSize: 9,
                  color: PdfColors.grey800,
                ),
              ),
            ),

            pw.SizedBox(height: 12),

            // Summary Statistics Widgets
            _buildSummaryStats(
              totalJournals: totalJournals,
              verifiedCount: verifiedCount,
              pendingCount: pendingCount,
              totalSick: totalSick,
              totalPermission: totalPermission,
              totalAlpha: totalAlpha,
              ttfBold: ttfBold,
              ttfRegular: ttfRegular,
            ),

            pw.SizedBox(height: 14),

            // Main Journal Data Table
            if (journals.isEmpty)
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(20),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Center(
                  child: pw.Text(
                    'Tidak ada data jurnal mengajar dalam kurun waktu yang dipilih.',
                    style: pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                      fontStyle: pw.FontStyle.italic,
                    ),
                  ),
                ),
              )
            else
              _buildJournalTable(
                journals: journals,
                schedules: schedules ?? [],
                classMap: classMap,
                subjectMap: subjectMap,
                dateFormat: dateFormat,
                ttfBold: ttfBold,
                ttfRegular: ttfRegular,
              ),

            pw.SizedBox(height: 24),

            // Signature Block Section + QR Validation
            _buildSignatureBlock(
              teacher: teacher,
              teacherNip: teacherNip,
              supervisorName:
                  (supervisorName != null && supervisorName.isNotEmpty)
                  ? supervisorName
                  : (school?.supervisorName ?? school?.headmasterName),
              supervisorNip: (supervisorNip != null && supervisorNip.isNotEmpty)
                  ? supervisorNip
                  : (school?.supervisorNip ?? school?.headmasterNip),
              printDateStr: printDateStr,
              qrPayload: qrVerifyUrl,
              verificationToken: verificationToken,
              ttfBold: ttfBold,
              ttfRegular: ttfRegular,
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  /// Header widget rendered at top of each page - Official School Kop Format
  static pw.Widget _buildHeader({
    SchoolModel? school,
    required String schoolName,
    required String periodStr,
    required pw.Font ttfBold,
    required pw.Font ttfRegular,
    required int pageNumber,
    required int totalPages,
    pw.ImageProvider? logoImage,
  }) {
    final gov =
        (school?.governmentHeader != null &&
            school!.governmentHeader!.isNotEmpty)
        ? school.governmentHeader!
        : '';
    final dept =
        (school?.departmentHeader != null &&
            school!.departmentHeader!.isNotEmpty)
        ? school.departmentHeader!
        : '';
    final sName = (school?.name != null && school!.name.isNotEmpty)
        ? school.name
        : schoolName;
    final addr = (school?.address != null && school!.address!.isNotEmpty)
        ? school.address!
        : '-';
    final postCode =
        (school?.postalCode != null && school!.postalCode!.isNotEmpty)
        ? school.postalCode!
        : '-';
    final phone = (school?.phone != null && school!.phone!.isNotEmpty)
        ? school.phone!
        : '-';

    // Website & Email Sanitization & Validation - Conditionally rendered
    final List<pw.Widget> webEmailRowChildren = [];
    final website = school?.website;
    if (website != null && website.isNotEmpty) {
      webEmailRowChildren.addAll([
        pw.Text(
          'Website: ',
          style: pw.TextStyle(
            font: ttfRegular,
            fontSize: 8,
            color: PdfColors.black,
          ),
        ),
        pw.Text(
          website,
          style: pw.TextStyle(
            font: ttfRegular,
            fontSize: 8,
            color: PdfColors.blue900,
            decoration: pw.TextDecoration.underline,
          ),
        ),
      ]);
    }
    final email = school?.email;
    if (email != null && email.isNotEmpty) {
      if (webEmailRowChildren.isNotEmpty) {
        webEmailRowChildren.add(pw.SizedBox(width: 10));
      }
      webEmailRowChildren.addAll([
        pw.Text(
          'Email: ',
          style: pw.TextStyle(
            font: ttfRegular,
            fontSize: 8,
            color: PdfColors.black,
          ),
        ),
        pw.Text(
          email,
          style: pw.TextStyle(
            font: ttfRegular,
            fontSize: 8,
            color: PdfColors.blue900,
            decoration: pw.TextDecoration.underline,
          ),
        ),
      ]);
    }

    final nss = (school?.nss != null && school!.nss!.isNotEmpty)
        ? school.nss!
        : '-';
    final npsn = (school?.npsn != null && school!.npsn!.isNotEmpty)
        ? school.npsn!
        : '-';

    return pw.Column(
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            // Left Side: Logo Sekolah
            if (logoImage != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 6),
                child: pw.Container(
                  width: 60,
                  height: 70,
                  alignment: pw.Alignment.center,
                  child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                ),
              )
            else
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 6),
                child: pw.Container(
                  width: 60,
                  height: 70,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(
                    shape: pw.BoxShape.circle,
                    border: pw.Border.all(color: PdfColors.black, width: 1),
                  ),
                  child: pw.Text(
                    'LOGO',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      font: ttfBold,
                      fontSize: 10,
                      color: PdfColors.black,
                    ),
                  ),
                ),
              ),
            pw.SizedBox(width: 12),

            // Middle: Official Kop Header Text
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  if (gov.isNotEmpty)
                    pw.Text(
                      gov.toUpperCase(),
                      style: pw.TextStyle(
                        font: ttfBold,
                        fontSize: 11,
                        letterSpacing: 0.5,
                        color: PdfColors.black,
                      ),
                    ),
                  if (dept.isNotEmpty)
                    pw.Text(
                      dept.toUpperCase(),
                      style: pw.TextStyle(
                        font: ttfBold,
                        fontSize: 12,
                        letterSpacing: 0.5,
                        color: PdfColors.black,
                      ),
                    ),
                  pw.Text(
                    sName.toUpperCase(),
                    style: pw.TextStyle(
                      font: ttfBold,
                      fontSize: 14,
                      letterSpacing: 0.8,
                      color: PdfColors.black,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '$addr Kode Pos: $postCode Telp. $phone',
                    style: pw.TextStyle(
                      font: ttfRegular,
                      fontSize: 8,
                      color: PdfColors.black,
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                  if (webEmailRowChildren.isNotEmpty) ...[
                    pw.SizedBox(height: 1),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.center,
                      children: webEmailRowChildren,
                    ),
                  ],
                  pw.SizedBox(height: 1),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Text(
                        'NSS: $nss',
                        style: pw.TextStyle(
                          font: ttfRegular,
                          fontSize: 8,
                          color: PdfColors.black,
                        ),
                      ),
                      pw.SizedBox(width: 40),
                      pw.Text(
                        'NPSN: $npsn',
                        style: pw.TextStyle(
                          font: ttfRegular,
                          fontSize: 8,
                          color: PdfColors.black,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 8),

            // Right side: Page Numbering indicator
            pw.Container(
              width: 50,
              alignment: pw.Alignment.topRight,
              child: pw.Text(
                'Hal. $pageNumber/$totalPages',
                style: pw.TextStyle(
                  font: ttfRegular,
                  fontSize: 8,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 6),

        // Double Horizontal Line (Kop Divider line - 1 thick line, 1 thin line)
        pw.Container(height: 2.2, color: PdfColors.black),
        pw.SizedBox(height: 1.2),
        pw.Container(height: 0.7, color: PdfColors.black),
      ],
    );
  }

  /// Footer widget rendered at bottom of pages
  static pw.Widget _buildFooter({
    required pw.Context context,
    required pw.Font ttfRegular,
  }) {
    return pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 10),
      child: pw.Text(
        'Dicetak secara otomatis melalui Sistem Jurnal Mengajar',
        style: pw.TextStyle(
          font: ttfRegular,
          fontSize: 7,
          color: PdfColors.grey500,
        ),
      ),
    );
  }

  /// Summary Statistics Boxes
  static pw.Widget _buildSummaryStats({
    required int totalJournals,
    required int verifiedCount,
    required int pendingCount,
    required int totalSick,
    required int totalPermission,
    required int totalAlpha,
    required pw.Font ttfBold,
    required pw.Font ttfRegular,
  }) {
    return pw.Row(
      children: [
        _buildStatCard(
          'Jurnal',
          '$totalJournals',
          PdfColors.blue800,
          ttfBold,
          ttfRegular,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          'Diterima',
          '$verifiedCount',
          PdfColors.green800,
          ttfBold,
          ttfRegular,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          'Pending',
          '$pendingCount',
          PdfColors.orange800,
          ttfBold,
          ttfRegular,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          'Sakit (S)',
          '$totalSick',
          PdfColors.purple800,
          ttfBold,
          ttfRegular,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          'Izin (I)',
          '$totalPermission',
          PdfColors.amber900,
          ttfBold,
          ttfRegular,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          'Alpha (A)',
          '$totalAlpha',
          PdfColors.red800,
          ttfBold,
          ttfRegular,
        ),
      ],
    );
  }

  static pw.Widget _buildStatCard(
    String label,
    String value,
    PdfColor color,
    pw.Font ttfBold,
    pw.Font ttfRegular,
  ) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              value,
              style: pw.TextStyle(font: ttfBold, fontSize: 11, color: color),
            ),
            pw.SizedBox(height: 1),
            pw.Text(
              label,
              style: pw.TextStyle(
                font: ttfRegular,
                fontSize: 7.5,
                color: PdfColors.grey700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Main Table Construction
  static pw.Widget _buildJournalTable({
    required List<JournalModel> journals,
    required List<ScheduleModel> schedules,
    required Map<String, String> classMap,
    required Map<String, String> subjectMap,
    required DateFormat dateFormat,
    required pw.Font ttfBold,
    required pw.Font ttfRegular,
  }) {
    final headers = [
      'No',
      'Tanggal',
      'Jam',
      'Kelas',
      'Mata Pelajaran',
      'Materi / Kegiatan Pembelajaran',
      'Absensi (S/I/A)',
      'Catatan',
      'Status',
    ];

    final data = journals.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final j = entry.value;
      final className = classMap[j.classId] ?? j.classId;
      final subjectName = subjectMap[j.subjectId] ?? j.subjectId;
      final dateStr = dateFormat.format(j.date);
      final attendanceStr =
          'S:${j.sickCount}, I:${j.permissionCount}, A:${j.alphaCount}';

      String statusText = 'Pending';
      if (j.status == 'verified' || j.status == 'approved') {
        statusText = 'Verifikasi';
      } else if (j.status == 'rejected') {
        statusText = 'Ditolak';
      }

      // Find matching schedules on the same day, class, subject, and teacher to build hour range
      final matching = schedules
          .where(
            (s) =>
                s.date.year == j.date.year &&
                s.date.month == j.date.month &&
                s.date.day == j.date.day &&
                s.classId == j.classId &&
                s.subjectId == j.subjectId &&
                s.teacherId == j.teacherId,
          )
          .toList();

      final hours = matching.map((s) => s.teachingHour).toSet().toList()
        ..sort();
      final String hourText;
      if (hours.isEmpty) {
        hourText = 'Ke-${j.teachingHour}';
      } else if (hours.length == 1) {
        hourText = 'Ke-${hours.first}';
      } else {
        hourText = 'Ke-${hours.first}-${hours.last}';
      }

      // Format catatan: bersihkan header "Keterangan Absensi:" agar langsung menampilkan rincian sakit, izin, alfa
      String noteStr = '-';
      if (j.note != null && j.note!.trim().isNotEmpty) {
        String cleanNote = j.note!.trim();
        cleanNote = cleanNote.replaceFirst(
          RegExp(r'^(Keterangan\s+)?Absensi:\s*', caseSensitive: false),
          '',
        );
        noteStr = cleanNote.isNotEmpty ? cleanNote : '-';
      }

      final tp = j.learningObjective?.trim();
      final materialDisplay = (tp != null && tp.isNotEmpty)
          ? 'TP/CP: $tp\n${j.material}'
          : j.material;

      return [
        '$idx',
        dateStr,
        hourText,
        className,
        subjectName,
        materialDisplay,
        attendanceStr,
        noteStr,
        statusText,
      ];
    }).toList();

    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      headerStyle: pw.TextStyle(
        font: ttfBold,
        fontSize: 8.5,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo800),
      cellStyle: pw.TextStyle(
        font: ttfRegular,
        fontSize: 8,
        color: PdfColors.grey900,
      ),
      cellHeight: 20,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.center,
        2: pw.Alignment.center,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerLeft,
        5: pw.Alignment.centerLeft,
        6: pw.Alignment.center,
        7: pw.Alignment.centerLeft,
        8: pw.Alignment.center,
      },
      columnWidths: {
        0: const pw.FixedColumnWidth(22), // No
        1: const pw.FixedColumnWidth(
          65,
        ), // Tanggal (cukup lebar untuk dd-MM-yyyy tanpa wrap)
        2: const pw.FixedColumnWidth(48), // Jam
        3: const pw.FixedColumnWidth(60), // Kelas
        4: const pw.FixedColumnWidth(85), // Mapel
        5: const pw.FlexColumnWidth(3), // Materi
        6: const pw.FixedColumnWidth(65), // Absensi
        7: const pw.FlexColumnWidth(2), // Catatan
        8: const pw.FixedColumnWidth(55), // Status
      },
    );
  }

  /// Official Signature Block Footer
  static pw.Widget _buildSignatureBlock({
    required TeacherModel teacher,
    String? teacherNip,
    String? supervisorName,
    String? supervisorNip,
    required String printDateStr,
    String? qrPayload,
    String? verificationToken,
    required pw.Font ttfBold,
    required pw.Font ttfRegular,
  }) {
    return pw.Container(
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          // Left Side: Supervisor / Headmaster
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'Mengetahui,',
                style: pw.TextStyle(font: ttfRegular, fontSize: 9),
              ),
              pw.Text(
                'Supervisor / Kepala Sekolah',
                style: pw.TextStyle(font: ttfRegular, fontSize: 9.5),
              ),
              pw.SizedBox(height: 45), // Space for physical signature & stamp
              pw.Text(
                (supervisorName != null && supervisorName.isNotEmpty)
                    ? supervisorName
                    : '( .................................................... )',
                style: pw.TextStyle(
                  font: ttfBold,
                  fontSize: 9.5,
                  decoration:
                      (supervisorName != null && supervisorName.isNotEmpty)
                      ? pw.TextDecoration.underline
                      : null,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                (supervisorNip != null && supervisorNip.isNotEmpty)
                    ? 'NIP. $supervisorNip'
                    : 'NIP. ........................................',
                style: pw.TextStyle(font: ttfRegular, fontSize: 8.5),
              ),
            ],
          ),

          // Center: QR Document Validation
          if (qrPayload != null && qrPayload.isNotEmpty)
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Container(
                  padding: const pw.EdgeInsets.all(4),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: qrPayload,
                    width: 48,
                    height: 48,
                    drawText: false,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'QR Validasi Dokumen',
                  style: pw.TextStyle(
                    font: ttfBold,
                    fontSize: 7.5,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  verificationToken != null
                      ? 'Scan / Kode: $verificationToken'
                      : 'Terverifikasi Sistem',
                  style: pw.TextStyle(
                    font: ttfRegular,
                    fontSize: 6.5,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),

          // Right Side: Teacher
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'Dicetak pada: $printDateStr',
                style: pw.TextStyle(font: ttfRegular, fontSize: 9),
              ),
              pw.Text(
                'Guru Pengajar',
                style: pw.TextStyle(font: ttfRegular, fontSize: 9.5),
              ),
              pw.SizedBox(height: 45), // Space for physical signature
              pw.Text(
                teacher.name.isNotEmpty ? teacher.name : '( Nama Guru )',
                style: pw.TextStyle(
                  font: ttfBold,
                  fontSize: 9.5,
                  decoration: pw.TextDecoration.underline,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                (teacherNip != null && teacherNip.isNotEmpty)
                    ? 'NIP. $teacherNip'
                    : ((teacher.nip != null && teacher.nip!.isNotEmpty)
                          ? 'NIP. ${teacher.nip}'
                          : 'NIP. ........................................'),
                style: pw.TextStyle(font: ttfRegular, fontSize: 8.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Rekapitulasi presensi kehadiran kelas (PDF).
  static Future<Uint8List> generateClassAttendancePdf({
    required String className,
    required String periodName,
    required String schoolName,
    SchoolModel? school,
    required List<StudentAttendanceSummary> studentSummaries,
    required int totalMeetings,
    required int totalStudents,
    required int totalPresent,
    required int totalSick,
    required int totalPermission,
    required int totalAlpha,
    required double attendanceRate,
    String? dateRangeText,
    String? homeroomTeacherName,
    String? homeroomTeacherNip,
    String? principalName,
    String? principalNip,
    @visibleForTesting
    Future<pw.ImageProvider?> Function(String url)? logoImageLoader,
    @visibleForTesting pw.Font? regularFontOverride,
    @visibleForTesting pw.Font? boldFontOverride,
    @visibleForTesting pw.Font? semiBoldFontOverride,
    @visibleForTesting bool compress = true,
  }) async {
    final pdf = pw.Document(compress: compress);

    // Fetch logo if available
    final logoImage = await _loadSchoolLogo(school, logoImageLoader);

    final ttfRegular =
        regularFontOverride ?? await PdfGoogleFonts.interRegular();
    final ttfBold = boldFontOverride ?? await PdfGoogleFonts.interBold();
    final ttfSemiBold =
        semiBoldFontOverride ?? await PdfGoogleFonts.interSemiBold();

    final fullDateFormat = DateFormat('d MMMM yyyy', 'id_ID');
    final printDateStr = fullDateFormat.format(AppHelper.nowInTimezone(school?.timezone));

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            // ── Kop Surat ──────────────────────────────────────────────────
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoImage != null)
                  pw.Container(
                    width: 55,
                    height: 55,
                    margin: const pw.EdgeInsets.only(right: 14),
                    child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                  ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text(
                        schoolName.toUpperCase(),
                        style: pw.TextStyle(
                          font: ttfBold,
                          fontSize: 14,
                          color: PdfColors.blueGrey900,
                        ),
                        textAlign: pw.TextAlign.center,
                      ),
                      if (school?.address != null && school!.address!.isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          school.address!,
                          style: pw.TextStyle(font: ttfRegular, fontSize: 8.5, color: PdfColors.grey700),
                          textAlign: pw.TextAlign.center,
                        ),
                      ],
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'LAPORAN REKAPITULASI PRESENSI KEHADIRAN SISWA',
                        style: pw.TextStyle(
                          font: ttfBold,
                          fontSize: 12,
                          color: PdfColors.blue800,
                        ),
                        textAlign: pw.TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.5, color: PdfColors.blueGrey800),
            pw.SizedBox(height: 8),

            // ── Metadata & Ringkasan ─────────────────────────────────────────
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Kelas: $className', style: pw.TextStyle(font: ttfBold, fontSize: 10)),
                    pw.SizedBox(height: 2),
                    pw.Text('Tahun Ajaran / Periode: $periodName', style: pw.TextStyle(font: ttfRegular, fontSize: 9)),
                    if (dateRangeText != null && dateRangeText.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text('Rentang Waktu: $dateRangeText', style: pw.TextStyle(font: ttfRegular, fontSize: 9)),
                    ],
                  ],
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.blue50,
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                    border: pw.Border.all(color: PdfColors.blue200, width: 0.8),
                  ),
                  child: pw.Row(
                    children: [
                      pw.Text('Total Siswa: $totalStudents  |  ', style: pw.TextStyle(font: ttfSemiBold, fontSize: 8.5)),
                      pw.Text('Pertemuan: $totalMeetings  |  ', style: pw.TextStyle(font: ttfSemiBold, fontSize: 8.5)),
                      pw.Text('Hadir: $totalPresent  |  ', style: pw.TextStyle(font: ttfSemiBold, fontSize: 8.5, color: PdfColors.green800)),
                      pw.Text('S: $totalSick  I: $totalPermission  A: $totalAlpha  |  ', style: pw.TextStyle(font: ttfSemiBold, fontSize: 8.5, color: PdfColors.orange800)),
                      pw.Text('Rata-rata: ${attendanceRate.toStringAsFixed(1)}%', style: pw.TextStyle(font: ttfBold, fontSize: 9, color: PdfColors.blue900)),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 12),

            // ── Tabel Rekap Siswa ────────────────────────────────────────────
            pw.TableHelper.fromTextArray(
              headers: [
                'No',
                'Nama Siswa',
                'NIS',
                'L/P',
                'Hadir (H)',
                'Sakit (S)',
                'Izin (I)',
                'Alfa (A)',
                'Total',
                '% Kehadiran',
                'Keterangan',
              ],
              data: List.generate(studentSummaries.length, (index) {
                final s = studentSummaries[index];
                return [
                  '${index + 1}',
                  s.student.displayName,
                  s.student.nis?.isNotEmpty == true ? s.student.nis! : '-',
                  s.student.gender == 'L' ? 'L' : (s.student.gender == 'P' ? 'P' : '-'),
                  '${s.presentCount}',
                  '${s.sickCount}',
                  '${s.permissionCount}',
                  '${s.alphaCount}',
                  '${s.totalMeetings}',
                  '${s.attendancePercentage.toStringAsFixed(1)}%',
                  s.performanceLabel,
                ];
              }),
              headerStyle: pw.TextStyle(
                font: ttfBold,
                fontSize: 8.5,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF1E3A8A), // Dark blue
              ),
              cellStyle: pw.TextStyle(
                font: ttfRegular,
                fontSize: 8,
                color: PdfColors.blueGrey900,
              ),
              cellAlignment: pw.Alignment.center,
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.center,
                3: pw.Alignment.center,
                4: pw.Alignment.center,
                5: pw.Alignment.center,
                6: pw.Alignment.center,
                7: pw.Alignment.center,
                8: pw.Alignment.center,
                9: pw.Alignment.center,
                10: pw.Alignment.center,
              },
              rowDecoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                ),
              ),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF8FAFC),
              ),
            ),
            pw.SizedBox(height: 20),

            // ── Tanda Tangan ─────────────────────────────────────────────────
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text('Mengetahui,', style: pw.TextStyle(font: ttfRegular, fontSize: 8.5)),
                    pw.Text('Kepala Sekolah', style: pw.TextStyle(font: ttfSemiBold, fontSize: 9)),
                    pw.SizedBox(height: 40),
                    pw.Text(
                      principalName?.isNotEmpty == true ? principalName! : '( ........................................ )',
                      style: pw.TextStyle(font: ttfBold, fontSize: 9, decoration: pw.TextDecoration.underline),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      principalNip?.isNotEmpty == true ? 'NIP. $principalNip' : 'NIP. ........................................',
                      style: pw.TextStyle(font: ttfRegular, fontSize: 8),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      'Dicetak pada: $printDateStr',
                      style: pw.TextStyle(font: ttfRegular, fontSize: 8.5),
                    ),
                    pw.Text('Wali Kelas / Guru Pembina', style: pw.TextStyle(font: ttfSemiBold, fontSize: 9)),
                    pw.SizedBox(height: 40),
                    pw.Text(
                      homeroomTeacherName?.isNotEmpty == true ? homeroomTeacherName! : '( ........................................ )',
                      style: pw.TextStyle(font: ttfBold, fontSize: 9, decoration: pw.TextDecoration.underline),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      homeroomTeacherNip?.isNotEmpty == true ? 'NIP. $homeroomTeacherNip' : 'NIP. ........................................',
                      style: pw.TextStyle(font: ttfRegular, fontSize: 8),
                    ),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  /// Generates a mass-export PDF recap for Admin across all teachers/classes.
  static Future<Uint8List> generateAdminRecapPdf({
    required List<JournalModel> journals,
    required List<TeacherModel> teachers,
    required List<ClassModel> classes,
    required List<SubjectModel> subjects,
    SchoolModel? school,
    String schoolName = 'Jurnal Mengajar',
    String filterLabel = 'Semua Jurnal',
    @visibleForTesting
    Future<pw.ImageProvider?> Function(String url)? logoImageLoader,
    @visibleForTesting pw.Font? regularFontOverride,
    @visibleForTesting pw.Font? boldFontOverride,
    @visibleForTesting bool compress = true,
  }) async {
    final pdf = pw.Document(compress: compress);
    final logoImage = await _loadSchoolLogo(school, logoImageLoader);

    final dateFormat = DateFormat('dd-MM-yyyy');
    final fullDateFormat = DateFormat('d MMMM yyyy', 'id_ID');
    final printDateStr = fullDateFormat.format(
      AppHelper.nowInTimezone(school?.timezone),
    );

    final sorted = [...journals]..sort((a, b) => b.date.compareTo(a.date));
    final periodStr = sorted.isEmpty
        ? '-'
        : '${dateFormat.format(sorted.last.date)} - ${dateFormat.format(sorted.first.date)}';

    final teacherMap = {for (final t in teachers) t.id: t.name};
    final classMap = {for (final c in classes) c.id: c.name};
    final subjectMap = {for (final s in subjects) s.id: s.name};

    final totalJournals = sorted.length;
    final verifiedCount = sorted
        .where((j) => j.status == 'verified' || j.status == 'approved')
        .length;
    final pendingCount = sorted.where((j) => j.status == 'pending').length;
    final rejectedCount = sorted.where((j) => j.status == 'rejected').length;

    final ttfRegular =
        regularFontOverride ?? await PdfGoogleFonts.interRegular();
    final ttfBold = boldFontOverride ?? await PdfGoogleFonts.interBold();
    final theme = pw.ThemeData.withFont(base: ttfRegular, bold: ttfBold);

    final headers = [
      'No',
      'Tanggal',
      'Jam',
      'Guru',
      'Kelas',
      'Mapel',
      'TP & Materi',
      'S/I/A',
      'Status',
    ];

    final rows = sorted.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final j = entry.value;
      final tp = j.learningObjective?.trim();
      final matDisplay = (tp != null && tp.isNotEmpty)
          ? 'TP: $tp\n${j.material}'
          : j.material;
      final statusText = AppHelper.getStatusLabel(j.status);

      return [
        '$idx',
        dateFormat.format(j.date),
        'Ke-${j.teachingHour}',
        teacherMap[j.teacherId] ?? '-',
        classMap[j.classId] ?? '-',
        subjectMap[j.subjectId] ?? '-',
        matDisplay,
        '${j.sickCount}/${j.permissionCount}/${j.alphaCount}',
        statusText,
      ];
    }).toList();

    final verificationToken =
        await ReportVerificationService.createVerification(
          reportType: 'admin_recap',
          schoolId: school?.id,
          schoolName: (school?.name != null && school!.name.isNotEmpty)
              ? school.name
              : schoolName,
          signerName: school?.headmasterName ?? school?.supervisorName,
          periodLabel: periodStr,
          totalJournals: totalJournals,
          verifiedCount: verifiedCount,
          filterLabel: filterLabel,
        );
    final qrPayload = AppLinksConfig.buildVerificationUrl(verificationToken);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        orientation: pw.PageOrientation.landscape,
        margin: const pw.EdgeInsets.all(28),
        theme: theme,
        header: (pw.Context context) => _buildHeader(
          school: school,
          schoolName: schoolName,
          periodStr: periodStr,
          ttfBold: ttfBold,
          ttfRegular: ttfRegular,
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          logoImage: logoImage,
        ),
        footer: (pw.Context context) =>
            _buildFooter(context: context, ttfRegular: ttfRegular),
        build: (pw.Context context) => [
          pw.SizedBox(height: 8),
          pw.Center(
            child: pw.Text(
              'REKAPITULASI JURNAL MENGAJAR GURU',
              style: pw.TextStyle(
                font: ttfBold,
                fontSize: 13,
                color: PdfColors.indigo900,
              ),
            ),
          ),
          pw.Center(
            child: pw.Text(
              'Filter: $filterLabel  |  Periode: $periodStr',
              style: pw.TextStyle(
                font: ttfRegular,
                fontSize: 8.5,
                color: PdfColors.grey700,
              ),
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            children: [
              _buildStatCard(
                'Total Jurnal',
                '$totalJournals',
                PdfColors.indigo800,
                ttfBold,
                ttfRegular,
              ),
              pw.SizedBox(width: 8),
              _buildStatCard(
                'Terverifikasi',
                '$verifiedCount',
                PdfColors.green800,
                ttfBold,
                ttfRegular,
              ),
              pw.SizedBox(width: 8),
              _buildStatCard(
                'Pending',
                '$pendingCount',
                PdfColors.orange800,
                ttfBold,
                ttfRegular,
              ),
              pw.SizedBox(width: 8),
              _buildStatCard(
                'Ditolak',
                '$rejectedCount',
                PdfColors.red800,
                ttfBold,
                ttfRegular,
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            headerStyle: pw.TextStyle(
              font: ttfBold,
              fontSize: 8,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo800),
            cellStyle: pw.TextStyle(
              font: ttfRegular,
              fontSize: 7.5,
              color: PdfColors.grey900,
            ),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
            headerPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 5,
            ),
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.center,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.centerLeft,
              6: pw.Alignment.centerLeft,
              7: pw.Alignment.center,
              8: pw.Alignment.center,
            },
            columnWidths: {
              0: const pw.FixedColumnWidth(22),
              1: const pw.FixedColumnWidth(58),
              2: const pw.FixedColumnWidth(36),
              3: const pw.FixedColumnWidth(90),
              4: const pw.FixedColumnWidth(52),
              5: const pw.FixedColumnWidth(75),
              6: const pw.FlexColumnWidth(3),
              7: const pw.FixedColumnWidth(42),
              8: const pw.FixedColumnWidth(56),
            },
          ),
          pw.SizedBox(height: 22),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    'Mengetahui,',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 9),
                  ),
                  pw.Text(
                    'Kepala Sekolah',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 9.5),
                  ),
                  pw.SizedBox(height: 45),
                  pw.Text(
                    (school?.headmasterName?.isNotEmpty == true)
                        ? school!.headmasterName!
                        : '( ........................................ )',
                    style: pw.TextStyle(font: ttfBold, fontSize: 9.5),
                  ),
                  pw.Text(
                    (school?.headmasterNip?.isNotEmpty == true)
                        ? 'NIP. ${school!.headmasterNip}'
                        : 'NIP. ................................',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 8.5),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.all(4),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(
                        color: PdfColors.grey400,
                        width: 0.6,
                      ),
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qrPayload,
                      width: 48,
                      height: 48,
                      drawText: false,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'QR Validasi Dokumen',
                    style: pw.TextStyle(
                      font: ttfBold,
                      fontSize: 7.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    'Dicetak pada: $printDateStr',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 9),
                  ),
                  pw.Text(
                    'Waka Kurikulum / Admin',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 9.5),
                  ),
                  pw.SizedBox(height: 45),
                  pw.Text(
                    (school?.supervisorName?.isNotEmpty == true)
                        ? school!.supervisorName!
                        : '( ........................................ )',
                    style: pw.TextStyle(font: ttfBold, fontSize: 9.5),
                  ),
                  pw.Text(
                    (school?.supervisorNip?.isNotEmpty == true)
                        ? 'NIP. ${school!.supervisorNip}'
                        : 'NIP. ................................',
                    style: pw.TextStyle(font: ttfRegular, fontSize: 8.5),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    return pdf.save();
  }
}

