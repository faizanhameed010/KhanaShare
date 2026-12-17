import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('AT-20: renders Urdu localization in RTL direction', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildKsTheme(),
        locale: const Locale('ur'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) =>
              Scaffold(body: Text(AppLocalizations.of(context)!.cashOnPickup)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('صرف پک اپ پر نقد ادائیگی'), findsOneWidget);
    final dir = Directionality.of(
      tester.element(find.text('صرف پک اپ پر نقد ادائیگی')),
    );
    expect(dir, TextDirection.rtl);
  });
}
