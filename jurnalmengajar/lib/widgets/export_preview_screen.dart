import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/helper.dart';

/// Halaman preview bersama untuk dokumen PDF sebelum diunduh/dibagikan.
/// Bytes PDF di-cache sekali agar token QR verifikasi tidak dibuat berulang.
class PdfExportPreviewScreen extends StatefulWidget {
  final String? title;
  final String fileName;
  final Future<Uint8List> Function() buildPdf;
  final PdfPageFormat? initialPageFormat;

  const PdfExportPreviewScreen({
    super.key,
    this.title,
    required this.fileName,
    required this.buildPdf,
    this.initialPageFormat,
  });

  @override
  State<PdfExportPreviewScreen> createState() => _PdfExportPreviewScreenState();
}

class _PdfExportPreviewScreenState extends State<PdfExportPreviewScreen> {
  late Future<Uint8List> _pdfFuture;
  Uint8List? _cachedBytes;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    _pdfFuture = _loadPdf();
  }

  Future<Uint8List> _loadPdf() async {
    final bytes = await widget.buildPdf();
    _cachedBytes = bytes;
    return bytes;
  }

  Future<void> _downloadOrShare() async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);
    try {
      final bytes = _cachedBytes ?? await _pdfFuture;
      await Printing.sharePdf(bytes: bytes, filename: widget.fileName);
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal mengunduh PDF. Silakan coba lagi.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayTitle =
        (widget.title != null && widget.title!.trim().isNotEmpty)
            ? widget.title!
            : widget.fileName
                .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: PdfPreview(
              build: (_) => _pdfFuture,
              pdfFileName: widget.fileName,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              useActions: false,
              initialPageFormat:
                  widget.initialPageFormat ?? PdfPageFormat.a4.landscape,
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 14.h),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : Colors.white,
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                height: 46.h,
                child: ElevatedButton.icon(
                  onPressed: _isDownloading ? null : _downloadOrShare,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                  icon: _isDownloading
                      ? SizedBox(
                          width: 18.w,
                          height: 18.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    _isDownloading ? 'Menyiapkan...' : 'Unduh dan Bagikan',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Halaman preview tabel data sebelum mengekspor file Excel (.xlsx).
class ExcelExportPreviewScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<String> headers;
  final List<List<String>> rows;
  final Future<void> Function() onDownload;

  const ExcelExportPreviewScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.headers,
    required this.rows,
    required this.onDownload,
  });

  @override
  State<ExcelExportPreviewScreen> createState() =>
      _ExcelExportPreviewScreenState();
}

class _ExcelExportPreviewScreenState extends State<ExcelExportPreviewScreen> {
  static const int _maxPreviewRows = 200;
  bool _isExporting = false;

  Future<void> _handleDownload() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await widget.onDownload();
      if (mounted) {
        AppHelper.showSnackBar(context, 'File Excel berhasil diunduh.');
      }
    } catch (e) {
      if (mounted) {
        AppHelper.showSnackBar(
          context,
          'Gagal mengekspor Excel. Silakan coba lagi.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final previewRows = widget.rows.length > _maxPreviewRows
        ? widget.rows.sublist(0, _maxPreviewRows)
        : widget.rows;
    final isTruncated = widget.rows.length > _maxPreviewRows;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Summary bar
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(7.r),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: const Icon(
                    Icons.table_view_rounded,
                    color: Color(0xFF10B981),
                    size: 18,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.subtitle,
                        style: GoogleFonts.hankenGrotesk(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        isTruncated
                            ? 'Menampilkan $_maxPreviewRows dari ${widget.rows.length} baris (semua baris ikut diunduh)'
                            : '${widget.rows.length} baris data siap diekspor',
                        style: GoogleFonts.hankenGrotesk(
                          fontSize: 11.5.sp,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Scrollable Data Table Preview
          Expanded(
            child: widget.rows.isEmpty
                ? Center(
                    child: Text(
                      'Tidak ada data untuk ditampilkan.',
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 13.sp,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  )
                : Scrollbar(
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      padding: EdgeInsets.all(12.w),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12.r),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(
                              const Color(0xFF1E3A8A),
                            ),
                            headingTextStyle: GoogleFonts.hankenGrotesk(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                            dataTextStyle: GoogleFonts.hankenGrotesk(
                              fontSize: 12.sp,
                              color: isDark
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF1E293B),
                            ),
                            columnSpacing: 20.w,
                            horizontalMargin: 14.w,
                            dataRowMinHeight: 38.h,
                            dataRowMaxHeight: 68.h,
                            border: TableBorder.symmetric(
                              inside: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                                width: 0.7,
                              ),
                            ),
                            columns: widget.headers
                                .map((h) => DataColumn(label: Text(h)))
                                .toList(),
                            rows: previewRows
                                .map(
                                  (r) => DataRow(
                                    cells: List.generate(
                                      widget.headers.length,
                                      (i) => DataCell(
                                        ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxWidth: 240.w,
                                          ),
                                          child: Text(
                                            i < r.length ? r[i] : '-',
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),

          // Bottom Download Action
          Container(
            padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 14.h),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : Colors.white,
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                height: 46.h,
                child: ElevatedButton.icon(
                  onPressed: (_isExporting || widget.rows.isEmpty)
                      ? null
                      : _handleDownload,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                  icon: _isExporting
                      ? SizedBox(
                          width: 18.w,
                          height: 18.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    _isExporting ? 'Mengekspor...' : 'Unduh Excel (.xlsx)',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
