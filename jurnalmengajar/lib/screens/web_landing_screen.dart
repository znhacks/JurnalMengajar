import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/config/app_links_config.dart';

/// Landing page khusus versi Web (`kIsWeb`).
/// Mengikuti arah desain `DESIGN.md`: rapi, tenang, akademik, dan fokus pada
/// dua aksi utama: Masuk (Web) dan Unduh di Play Store.
class WebLandingScreen extends StatelessWidget {
  const WebLandingScreen({super.key});

  Future<void> _openPlayStore() async {
    final uri = Uri.tryParse(AppLinksConfig.playStoreUrl);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final surfaceColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final bodyColor = isDark
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF475569);
    final mutedColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Top Navbar ───────────────────────────────────────────
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: isDark
                                ? const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  )
                                : EdgeInsets.zero,
                            decoration: isDark
                                ? BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                  )
                                : null,
                            child: Image.asset(
                              'assets/logo_jurnal_mengajar.png',
                              height: 30,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => context.go('/register'),
                            style: TextButton.styleFrom(
                              foregroundColor: bodyColor,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              textStyle: GoogleFonts.hankenGrotesk(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: const Text('Daftar'),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () => context.go('/login'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              textStyle: GoogleFonts.hankenGrotesk(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: const Text('Masuk'),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── Hero Section ─────────────────────────────────────────
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Image.asset(
                              'assets/hero_classroom_bg.jpg',
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned.fill(
                            child: ColoredBox(
                              color: const Color(
                                0xFF1E3A8A,
                              ).withValues(alpha: 0.60),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 32,
                            ),
                            child: LayoutBuilder(
                              builder: (context, heroConstraints) {
                                final isWideHero =
                                    heroConstraints.maxWidth >= 680;
                                final heroText = Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: ShapeDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.18,
                                        ),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        'Platform KBM Guru & Sekolah',
                                        style: GoogleFonts.hankenGrotesk(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'Catat Jurnal Mengajar & Presensi Kelas Lebih Mudah',
                                      style: GoogleFonts.hankenGrotesk(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Dokumentasikan materi, tujuan pembelajaran, kehadiran siswa, serta pantau jadwal anda.',
                                      style: GoogleFonts.hankenGrotesk(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        height: 1.5,
                                        color: Colors.white.withValues(
                                          alpha: 0.92,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    Wrap(
                                      spacing: 12,
                                      runSpacing: 12,
                                      children: [
                                        ElevatedButton.icon(
                                          onPressed: () => context.go('/login'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: const Color(
                                              0xFF1E3A8A,
                                            ),
                                            elevation: 0,
                                            minimumSize: const Size(0, 46),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 22,
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.login_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            'Masuk ke Web',
                                            style: GoogleFonts.hankenGrotesk(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: _openPlayStore,
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            backgroundColor: Colors.black
                                                .withValues(alpha: 0.18),
                                            side: BorderSide(
                                              color: Colors.white.withValues(
                                                alpha: 0.75,
                                              ),
                                            ),
                                            minimumSize: const Size(0, 46),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 22,
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.shop_rounded,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                          label: Text(
                                            'Unduh di Play Store',
                                            style: GoogleFonts.hankenGrotesk(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    Row(
                                      children: [
                                        Text(
                                          'Belum memiliki akun? ',
                                          style: GoogleFonts.hankenGrotesk(
                                            fontSize: 13,
                                            color: Colors.white.withValues(
                                              alpha: 0.85,
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () => context.go('/register'),
                                          child: Text(
                                            'Daftar di sini',
                                            style: GoogleFonts.hankenGrotesk(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                              decoration:
                                                  TextDecoration.underline,
                                              decorationColor: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                );

                                final heroMockups = Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _PhonePreviewFrame(
                                      assetPath:
                                          'assets/ss_guru_dashboard.jpg',
                                      label: 'Mode Guru',
                                      borderColor: Colors.white.withValues(
                                        alpha: 0.45,
                                      ),
                                      mutedColor: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    _PhonePreviewFrame(
                                      assetPath:
                                          'assets/ss_admin_dashboard.jpg',
                                      label: 'Mode Admin',
                                      borderColor: Colors.white.withValues(
                                        alpha: 0.45,
                                      ),
                                      mutedColor: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                    ),
                                  ],
                                );

                                if (isWideHero) {
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Expanded(flex: 6, child: heroText),
                                      const SizedBox(width: 24),
                                      Flexible(flex: 5, child: heroMockups),
                                    ],
                                  );
                                }

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    heroText,
                                    const SizedBox(height: 24),
                                    Center(child: heroMockups),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── Ringkasan Fitur Utama ─────────────────────────────────
                    Text(
                      'Fitur Utama',
                      style: GoogleFonts.hankenGrotesk(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 640;
                        final cardWidth = isWide
                            ? (constraints.maxWidth - 24) / 3
                            : constraints.maxWidth;

                        final features = [
                          (
                            icon: Icons.cloud_off_rounded,
                            title: 'Tetap Jalan Saat Offline',
                            desc:
                                'Isi jurnal dan lampiran foto di kelas walau sinyal lemah; data otomatis tersinkron saat koneksi kembali.',
                          ),
                          (
                            icon: Icons.sensors_rounded,
                            title: 'Monitoring',
                            desc:
                                'Admin dan Kepala Sekolah dapat memantau kelas yang sudah terisi maupun kosong secara langsung.',
                          ),
                          (
                            icon: Icons.qr_code_2_rounded,
                            title: 'Laporan PDF & QR Validasi',
                            desc:
                                'Unduh rekap lengkap dengan Tujuan Pembelajaran, Excel, dan QR keaslian dokumen.',
                          ),
                        ];

                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: features
                              .map(
                                (f) => SizedBox(
                                  width: cardWidth,
                                  child: Container(
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: surfaceColor,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: const Color(
                                              0xFF2563EB,
                                            ).withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Icon(
                                            f.icon,
                                            size: 20,
                                            color: const Color(0xFF2563EB),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          f.title,
                                          style: GoogleFonts.hankenGrotesk(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: titleColor,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          f.desc,
                                          style: GoogleFonts.hankenGrotesk(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            height: 1.45,
                                            color: bodyColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),

                    const SizedBox(height: 24),

                    // ── Footer ───────────────────────────────────────────────
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '© 2026 Jurnal Mengajar • UBIG',
                            style: GoogleFonts.hankenGrotesk(
                              fontSize: 12,
                              color: mutedColor,
                            ),
                          ),
                          InkWell(
                            onTap: _openPlayStore,
                            child: Text(
                              'Google Play Store',
                              style: GoogleFonts.hankenGrotesk(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF2563EB),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhonePreviewFrame extends StatelessWidget {
  final String assetPath;
  final String label;
  final Color borderColor;
  final Color mutedColor;

  const _PhonePreviewFrame({
    required this.assetPath,
    required this.label,
    required this.borderColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 140,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(assetPath, fit: BoxFit.cover),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: GoogleFonts.hankenGrotesk(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: mutedColor,
          ),
        ),
      ],
    );
  }
}
