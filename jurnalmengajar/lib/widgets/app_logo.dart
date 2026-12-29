import 'package:flutter/material.dart';

/// Aset logo Jurnal Mengajar: gelap untuk latar terang, putih untuk latar gelap.
abstract final class AppLogoAssets {
  static const String dark = 'assets/logo-jurnal-mengajar-teks.png';
  static const String white = 'assets/logo-jurnal-mengajar-teks-light.png';
}

/// Logo yang mengikuti tema aplikasi.
/// Isi [onDark] untuk latar gelap tetap seperti wave biru di layar autentikasi.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.height,
    this.width,
    this.fit = BoxFit.contain,
    this.onDark,
  });

  final double? height;
  final double? width;
  final BoxFit fit;
  final bool? onDark;

  @override
  Widget build(BuildContext context) {
    final useWhiteLogo =
        onDark ?? (Theme.of(context).brightness == Brightness.dark);
    return Image.asset(
      useWhiteLogo ? AppLogoAssets.white : AppLogoAssets.dark,
      height: height,
      width: width,
      fit: fit,
    );
  }
}
