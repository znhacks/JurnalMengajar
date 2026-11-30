/// Konfigurasi URL untuk Deep Link / Android App Links & fallback Play Store
/// pada QR Code verifikasi dokumen PDF.
class AppLinksConfig {
  /// Domain web publik yang melayani halaman `/verify/:token` dan `/.well-known/assetlinks.json`.
  /// Ubah nilai ini jika menggunakan custom domain (mis. `https://jurnal.ubigdev.com`).
  static const String webAppBaseUrl = 'https://jurnal-mengajar-ebcc6.web.app';

  /// Package name Android (sesuai `applicationId` di `android/app/build.gradle.kts`).
  static const String androidPackageName = 'com.example.jurnalmengajar';

  /// URL halaman aplikasi di Google Play Store sebagai fallback ketika aplikasi
  /// belum terpasang atau perlu pembaruan.
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=$androidPackageName';

  static String buildVerificationUrl(String token) =>
      '$webAppBaseUrl/verify/$token';
}
