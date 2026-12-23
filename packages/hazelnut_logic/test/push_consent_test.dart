import 'dart:convert';

import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage implements SecureStorageService {
  final Map<String, String> values = {};
  @override
  Future<String> getToken(String key) async => values[key] ?? "";
  @override
  Future<void> saveToken(String key, String token) async => values[key] = token;
  @override
  Future<void> deleteToken(String key) async => values.remove(key);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ws implements WebSocketService {
  final List<Map<String, dynamic>> sent = [];
  @override
  Future<void> sendRaw(String raw) async => sent.add(jsonDecode(raw));
  @override
  Future<void> sendMessage(String raw) async => sent.add(jsonDecode(raw));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Db implements DatabaseService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();

  final List<String> google = []; // Aufrufe an Firebase
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel("plugins.flutter.io/firebase_messaging"), (call) async {
    google.add(call.method);
    return call.method == "Messaging#getToken" ? {"token": "google-token"} : null;
  });
  messenger.setMockMethodCallHandler(const MethodChannel("plugins.flutter.io/firebase_app_installations"), (call) async {
    google.add(call.method);
    return call.method.contains("Listener") ? "kanal" : null;
  });

  late _Storage storage;
  late _Ws ws;

  Future<AuthService> service({required bool notifications, required bool setupComplete}) async {
    SharedPreferences.setMockInitialValues({"notifications": notifications, "setupComplete": setupComplete});
    google.clear();
    storage = _Storage();
    ws = _Ws();
    return AuthService(
      webSocketBus: WebSocketBus(),
      secureStorageService: storage,
      prefsService: await PreferencesService.create(),
      databaseService: _Db(),
      webSocketService: ws,
      loadingService: LoadingService(),
    );
  }

  setUpAll(() async => await Firebase.initializeApp());

  testWidgets("Nein: Registrierung ohne Token und ohne Anfrage an Google", (tester) async {
    final auth = await service(notifications: false, setupComplete: false);
    await tester.pumpWidget(const SizedBox());
    expect(await auth.signUp(tester.element(find.byType(SizedBox)), "bob"), isTrue);
    expect(ws.sent.single["body"], {"type": "signup", "username": "bob", "notifications": false});
    expect(google, isEmpty);
  });

  testWidgets("Ja: Registrierung mit Token", (tester) async {
    final auth = await service(notifications: true, setupComplete: false);
    await tester.pumpWidget(const SizedBox());
    expect(await auth.signUp(tester.element(find.byType(SizedBox)), "bob"), isTrue);
    expect(ws.sent.single["body"]["notifications"], isTrue);
    expect(ws.sent.single["body"]["fcmToken"], "google-token");
    expect(base64Decode(ws.sent.single["body"]["pushKey"]), hasLength(32));
  });

  test("Altes Konto mit Nein: Kennung wird bei Google und auf dem Server gelöscht", () async {
    final auth = await service(notifications: false, setupComplete: true);
    storage.values["fcmToken"] = "alt";
    await auth.syncPush();
    expect(google, isNot(contains("Messaging#getToken")));
    expect(google, containsAll(["Messaging#deleteToken", "FirebaseInstallations#delete"]));
    expect(ws.sent.single, {"header": "set_push", "body": {"fcmToken": null}});
  });

  test("Ja, aber noch kein Schlüssel für Push-Inhalte: Schlüssel erzeugen und mit dem Token melden", () async {
    final auth = await service(notifications: true, setupComplete: true);
    storage.values["fcmToken"] = "google-token";
    await auth.syncPush();
    expect(ws.sent.single, {
      "header": "set_push",
      "body": {"fcmToken": "google-token", "pushKey": storage.values["pushKey"]},
    });

    // Unbestätigt: nächster Start meldet denselben Schlüssel erneut
    await auth.syncPush();
    expect(ws.sent.last, ws.sent.first);
  });

  test("Ja und Server kennt Token und Schlüssel: nichts zu senden", () async {
    final auth = await service(notifications: true, setupComplete: true);
    storage.values.addAll({"fcmToken": "google-token", "pushKey": "schluessel"});
    await auth.syncPush();
    expect(ws.sent, isEmpty);
  });
}
