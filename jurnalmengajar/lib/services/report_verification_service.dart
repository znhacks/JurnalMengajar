import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class ReportVerificationRecord {
  final String token;
  final String reportType;
  final String schoolName;
  final String? teacherName;
  final String? signerName;
  final String periodLabel;
  final int totalJournals;
  final int verifiedCount;
  final String? filterLabel;
  final DateTime createdAt;

  const ReportVerificationRecord({
    required this.token,
    required this.reportType,
    required this.schoolName,
    this.teacherName,
    this.signerName,
    required this.periodLabel,
    required this.totalJournals,
    required this.verifiedCount,
    this.filterLabel,
    required this.createdAt,
  });

  factory ReportVerificationRecord.fromJson(Map<String, dynamic> json) {
    return ReportVerificationRecord(
      token: json['token']?.toString() ?? '',
      reportType: json['report_type']?.toString() ?? 'teacher_journal',
      schoolName: json['school_name']?.toString() ?? '-',
      teacherName: json['teacher_name']?.toString(),
      signerName: json['signer_name']?.toString(),
      periodLabel: json['period_label']?.toString() ?? '-',
      totalJournals: (json['total_journals'] as num?)?.toInt() ?? 0,
      verifiedCount: (json['verified_count'] as num?)?.toInt() ?? 0,
      filterLabel: json['filter_label']?.toString(),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class ReportVerificationService {
  static const String _table = 'report_verifications';
  static const _uuid = Uuid();

  /// Membuat token verifikasi unik dan menyimpannya ke Supabase (best-effort
  /// agar generate PDF tetap berjalan walau offline atau saat unit test).
  static Future<String> createVerification({
    required String reportType,
    required String schoolName,
    required String periodLabel,
    String? schoolId,
    String? teacherId,
    String? teacherName,
    String? signerName,
    int totalJournals = 0,
    int verifiedCount = 0,
    String? filterLabel,
  }) async {
    final token = _uuid
        .v4()
        .replaceAll('-', '')
        .substring(0, 16)
        .toUpperCase();

    try {
      final client = Supabase.instance.client;
      final currentUid = client.auth.currentUser?.id;
      await client.from(_table).insert({
        'token': token,
        'report_type': reportType,
        if (schoolId != null && schoolId.isNotEmpty) 'school_id': schoolId,
        'school_name': schoolName,
        if (teacherId != null && teacherId.isNotEmpty) 'teacher_id': teacherId,
        if (teacherName != null && teacherName.isNotEmpty)
          'teacher_name': teacherName,
        if (signerName != null && signerName.isNotEmpty)
          'signer_name': signerName,
        'period_label': periodLabel,
        'total_journals': totalJournals,
        'verified_count': verifiedCount,
        if (filterLabel != null && filterLabel.isNotEmpty)
          'filter_label': filterLabel,
        'created_by': ?currentUid,
      });
    } catch (e) {
      debugPrint('[ReportVerificationService] Insert skipped/failed: $e');
    }

    return token;
  }

  /// Mengambil metadata verifikasi dokumen berdasarkan token publik.
  static Future<ReportVerificationRecord?> fetchVerification(String token) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) return null;

    try {
      final row = await Supabase.instance.client
          .from(_table)
          .select()
          .eq('token', cleanToken)
          .maybeSingle();

      if (row == null) return null;
      return ReportVerificationRecord.fromJson(row);
    } catch (e) {
      throw Exception('Gagal memuat data verifikasi dokumen: $e');
    }
  }
}
