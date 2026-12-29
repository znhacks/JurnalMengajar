import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurnalmengajar/widgets/app_logo.dart';

void main() {
  Future<String> pumpLogo(
    WidgetTester tester, {
    required Brightness brightness,
    bool? onDark,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(body: AppLogo(onDark: onDark)),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    return (image.image as AssetImage).assetName;
  }

  testWidgets('latar terang memakai logo gelap', (tester) async {
    expect(
      await pumpLogo(tester, brightness: Brightness.light),
      AppLogoAssets.dark,
    );
  });

  testWidgets('mode gelap memakai logo putih', (tester) async {
    expect(
      await pumpLogo(tester, brightness: Brightness.dark),
      AppLogoAssets.white,
    );
  });

  testWidgets('onDark memaksa logo putih di tema terang', (tester) async {
    expect(
      await pumpLogo(tester, brightness: Brightness.light, onDark: true),
      AppLogoAssets.white,
    );
  });
}
