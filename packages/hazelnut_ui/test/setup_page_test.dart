import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_ui/pages/setup_page.dart';
import 'package:hazelnut_ui/pages/setup_screens/setup_page_2.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage implements SecureStorageService {
  @override
  Future<String> getToken(String key) async => "";
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Deps implements AppDependencies {
  _Deps(this.prefsService);
  @override
  final PreferencesService prefsService;
  @override
  final SecureStorageService secureStorageService = _Storage();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('Seite 2 ist vorab gebaut und sperrt nur sich selbst', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final deps = _Deps(await PreferencesService.create());
    await tester.pumpWidget(ProviderScope(
      overrides: [appDependenciesProvider.overrideWithValue(deps)],
      child: MaterialApp(theme: lightMode, home: const SetupPage()),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SetupPage2, skipOffstage: false), findsOneWidget);

    double seite() => tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap("Weiter");
    expect(seite(), 1);
    await tap("Weiter"); // kein Name
    expect(seite(), 1);

    await tester.enterText(find.byType(TextField), "Sascha");
    await tester.pumpAndSettle();
    await tap("Weiter");
    expect(seite(), 2);
    await tap("Zurück");
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, "Sascha");
    await tap("Weiter");
    expect(seite(), 2);
  });
}
