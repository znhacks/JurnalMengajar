import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/config/app_links_config.dart';
import '../services/report_verification_service.dart';

/// Halaman publik verifikasi keaslian dokumen PDF (dapat diakses dari App Links
/// di aplikasi maupun fallback Web browser saat aplikasi belum terpasang).
class VerifyDocumentScreen extends StatefulWidget {
  final String token;

  const VerifyDocumentScreen({super.key, required this.token});

  @override
  State<VerifyDocumentScreen> createState() => _VerifyDocumentScreenState();
}

class _VerifyDocumentScreenState extends State<VerifyDocumentScreen> {
  late Future<ReportVerificationRecord?> _future;

  @override
  void initState() {
    super.initState();
    _future = ReportVerificationService.fetchVerification(widget.token);
  }

  String _reportTitle(String type) {
    switch (type) {
      case 'admin_recap':
        return 'Rekapitulasi Jurnal Mengajar (Admin)';
      case 'class_attendance':
        return 'Rekap Kehadiran Siswa per Kelas';
      default:
        return 'Laporan Jurnal Mengajar Guru';
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          'Verifikasi Dokumen',
          style: GoogleFonts.hankenGrotesk(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(20.w),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: FutureBuilder<ReportVerificationRecord?>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return _buildErrorCard(
                      isDark,
                      'Gagal Memeriksa Dokumen',
                      'Terjadi gangguan koneksi saat memvalidasi token. Silakan coba lagi.',
                    );
                  }

                  final record = snapshot.data;
                  if (record == null) {
                    return _buildErrorCard(
                      isDark,
                      'Dokumen Tidak Terdaftar',
                      'Kode verifikasi "${widget.token}" tidak ditemukan di sistem. Pastikan QR berasal dari dokumen resmi Jurnal Mengajar.',
                    );
                  }

                  return _buildVerifiedCard(context, isDark, record);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerifiedCard(
    BuildContext context,
    bool isDark,
    ReportVerificationRecord record,
  ) {
    final dateStr = DateFormat('d MMMM yyyy, HH:mm', 'id_ID').format(
      record.createdAt.toLocal(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.all(20.w),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.4),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                padding: EdgeInsets.all(14.r),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.verified_rounded,
                  color: Color(0xFF10B981),
                  size: 40,
                ),
              ),
              SizedBox(height: 12.h),
              Text(
                'DOKUMEN ASLI TERVERIFIKASI',
                textAlign: TextAlign.center,
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF059669),
                  letterSpacing: 0.4,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                _reportTitle(record.reportType),
                textAlign: TextAlign.center,
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              SizedBox(height: 16.h),
              const Divider(height: 1),
              SizedBox(height: 14.h),
              _infoRow('Instansi / Sekolah', record.schoolName, isDark),
              if (record.teacherName != null &&
                  record.teacherName!.isNotEmpty)
                _infoRow('Guru Pengajar', record.teacherName!, isDark),
              if (record.signerName != null && record.signerName!.isNotEmpty)
                _infoRow('Penandatangan', record.signerName!, isDark),
              _infoRow('Periode Laporan', record.periodLabel, isDark),
              if (record.filterLabel != null && record.filterLabel!.isNotEmpty)
                _infoRow('Filter', record.filterLabel!, isDark),
              _infoRow(
                'Total Jurnal',
                '${record.totalJournals} (${record.verifiedCount} terverifikasi)',
                isDark,
              ),
              _infoRow('Tanggal Cetak', dateStr, isDark),
              _infoRow('Token Verifikasi', record.token, isDark),
            ],
          ),
        ),
        SizedBox(height: 14.h),
        _buildActionBanner(context, isDark),
      ],
    );
  }

  Widget _buildErrorCard(bool isDark, String title, String message) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.all(20.w),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: const Color(0xFFE11D48).withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            children: [
              Container(
                padding: EdgeInsets.all(14.r),
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.gpp_bad_rounded,
                  color: Color(0xFFE11D48),
                  size: 40,
                ),
              ),
              SizedBox(height: 12.h),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFE11D48),
                ),
              ),
              SizedBox(height: 6.h),
              Text(
                message,
                textAlign: TextAlign.center,
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 12.5.sp,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 14.h),
        _buildActionBanner(context, isDark),
      ],
    );
  }

  Widget _buildActionBanner(BuildContext context, bool isDark) {
    if (kIsWeb) {
      return Container(
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFBFDBFE),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Gunakan Aplikasi Jurnal Mengajar',
              style: GoogleFonts.hankenGrotesk(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF1E3A8A),
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              'Jika aplikasi belum terpasang atau versi lama, silakan install/update melalui Google Play Store.',
              style: GoogleFonts.hankenGrotesk(
                fontSize: 11.5.sp,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF3B82F6),
              ),
            ),
            SizedBox(height: 12.h),
            ElevatedButton.icon(
              onPressed: () => _openUrl(AppLinksConfig.playStoreUrl),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 11.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.r),
                ),
              ),
              icon: const Icon(Icons.shop_rounded, size: 18),
              label: Text(
                'Install / Update di Play Store',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: () => context.go('/'),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF2563EB),
        foregroundColor: Colors.white,
        elevation: 0,
        padding: EdgeInsets.symmetric(vertical: 12.h),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.r),
        ),
      ),
      icon: const Icon(Icons.home_rounded, size: 18),
      label: Text(
        'Buka Aplikasi Jurnal Mengajar',
        style: GoogleFonts.hankenGrotesk(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value, bool isDark) {
    return Padding(
      padding: EdgeInsets.only(bottom: 9.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125.w,
            child: Text(
              label,
              style: GoogleFonts.hankenGrotesk(
                fontSize: 12.sp,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.hankenGrotesk(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
