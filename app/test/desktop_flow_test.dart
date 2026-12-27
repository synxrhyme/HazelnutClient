@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_actions.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/device_key_service.dart';
import 'package:hazelnut_logic/device_key_windows.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_ui_desktop/hazelnut_ui_desktop.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_server.dart';

// Zwei Desktop-Sitzungen am lokalen Server, mit echten verschlüsselten Datenbanken.
// Start: flutter test --dart-define=ID=test-identifier test/desktop_flow_test.dart
// Braucht sqlcipher.dll aus dem Windows-Build im PATH.
class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Prefs implements PreferencesService {
  final Map<String, Object> values = {};
  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Shell extends DesktopShell {
  _Shell(super.preferences);
  final List<String> notifications = [];
  bool inFront = true;
  @override
  Future<bool> isInFront() async => inFront;
  @override
  Future<void> notify({required int chatId, required String title, required String body}) async =>
      notifications.add('$title | $body');
}

class _NoContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Client {
  _Client(this.name, this.session, this.storage, this.shell) {
    session.deps.webSocketBus.on('SHOW_SNACKBAR').listen((n) => notices.add((n as Map)['title']));
  }

  final String name;
  final DesktopSession session;
  final MemoryStorage storage;
  final _Shell shell;
  final List<String> notices = [];

  static Future<_Client> start(String name, LocalServer server, Directory root) async {
    final dir = await Directory('${root.path}/$name').create();
    PathProviderPlatform.instance = _Paths(dir.path);
    final storage = MemoryStorage();
    final prefs = _Prefs();
    final bus = WebSocketBus();
    final crypto = server.crypto();
    final database = await DatabaseService.create(secureStorage: storage);
    final shell = _Shell(DesktopPreferences(await SharedPreferences.getInstance()));
    final session = DesktopSession(
      AppDependencies(
        secureStorageService: storage,
        prefsService: prefs,
        databaseService: database,
        webSocketBus: bus,
        loadingService: LoadingService(),
        webSocketService: WebSocketService(
          webSocketBus: bus,
          secureStorage: storage,
          preferences: prefs,
          databaseService: database,
          handshake: WebSocketHandshake(cryptoService: crypto),
          cryptoService: crypto,
          deviceKey: DeviceKeyService(WindowsDeviceKeyStore('hazelnut_flow_test_$name')),
        ),
      ),
      shell,
    );
    await session.start(server.url);
    return _Client(name, session, storage, shell);
  }

  ChatActions get actions => session.container.read(chatActionsProvider);
  MessageProvider get messages => session.container.read(messageProviderProvider);
  Future<dynamic> next(String event) => session.deps.webSocketBus.on(event).first.timeout(const Duration(seconds: 15));

  Future<void> register() async {
    await _until(() => session.connection.value == Connection.connecting);
    await session.container.read(authServiceProvider).signUp(_NoContext(), name);
    await _until(() => session.registered.value && session.connection.value == Connection.online);
  }

  Future<void> stop() async {
    await session.deps.webSocketService.close(true);
    await Future.delayed(const Duration(milliseconds: 500)); // letzte Bestätigungen noch verarbeiten
    await session.dispose();
    await session.deps.webSocketService.deviceKey.delete();
    final db = session.deps.databaseService;
    await Future.wait([db.chatDb.close(), db.messageDb.close(), db.userDb.close()]);
  }
}

Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Zeit abgelaufen');
    await Future.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // sonst ersetzt flutter_test jede Verbindung

  test('Zwei Clients: registrieren, erstellen, beitreten, schreiben, lesen', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('hazelnut_flow');
    final server = await LocalServer.start();
    final anna = await _Client.start('anna', server, root);
    final ben = await _Client.start('ben', server, root);
    addTearDown(() async {
      await anna.stop();
      await ben.stop();
      await server.stop();
      await root.delete(recursive: true);
    });

    await anna.register();
    await ben.register();
    expect(anna.session.username.value, 'anna');

    final created = anna.next('CHAT_CREATED');
    await anna.actions.createChat('Ablauf', 'geheim-123');
    final int chatId = await created;

    final refused = ben.next('SHOW_SNACKBAR');
    await ben.actions.joinChat('Ablauf', 'falsch-456');
    expect((await refused as Map)['title'], 'Falsches Passwort');

    final joined = ben.next('CHAT_JOINED');
    await ben.actions.joinChat('Ablauf', 'geheim-123');
    expect(await joined, chatId);
    await _until(() => ben.session.container.read(chatProviderProvider).chats.isNotEmpty);
    await Future.delayed(const Duration(milliseconds: 300));
    expect((await anna.session.deps.databaseService.getUsersForChat(chatId)).single.username, 'ben');

    // Fenster im Hintergrund: Meldung ja, gelesen erst beim Öffnen
    anna.shell.inFront = ben.shell.inFront = false;
    expect(await anna.actions.sendText(chatId, 'Hallo Ben'), isTrue);
    await _until(() => ben.messages.messagesForChat(chatId).isNotEmpty);
    expect(ben.messages.messagesForChat(chatId).single.text, 'Hallo Ben');
    await _until(() => ben.shell.notifications.isNotEmpty);
    expect(ben.shell.notifications, ['Ablauf | anna: Hallo Ben']);
    await _until(() => anna.messages.messagesForChat(chatId).single.status == 1);

    await ben.actions.markRead(chatId);
    await _until(() => anna.messages.messagesForChat(chatId).single.status == 2);

    // Ohne Vorschau steht nichts Privates in der Meldung, mit dem Fenster im Vordergrund kommt keine
    await anna.shell.preferences.setPreview(false);
    expect(await ben.actions.sendText(chatId, 'Hallo Anna'), isTrue);
    await _until(() => anna.shell.notifications.isNotEmpty);
    expect(anna.shell.notifications, ['Hazelnut | Neue Nachricht']);
    anna.shell.inFront = true;
    expect(await ben.actions.sendText(chatId, 'Noch da?'), isTrue);
    await _until(() => anna.messages.messagesForChat(chatId).length == 3);
    expect(anna.shell.notifications, hasLength(1));

    // Die Debug-Ansicht kennt den ganzen Verkehr, aber keine Geheimnisse
    final log = jsonEncode([for (final f in ben.session.frames.frames) [f.header, f.body]]);
    expect(log, allOf(contains('key_exchange'), contains('join_chat'), contains('broadcast_message'), contains('Hallo Ben')));
    final secrets = ['geheim-123', 'falsch-456', ben.storage.tokens['authToken']!];
    for (final secret in secrets) {
      expect(log, isNot(contains(secret)));
    }
    for (final proof in RegExp(r'"(deviceKey|deviceSignature|authToken|chatAuth)":"([^"]*)"').allMatches(log)) {
      expect(proof[2], '•••');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
