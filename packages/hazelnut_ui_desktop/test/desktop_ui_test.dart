import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/hazelnut_ui_desktop.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Aus app/ starten: flutter test ../packages/hazelnut_ui_desktop/test
// Mit gesetztem HAZELNUT_SHOTS=<Ordner> entstehen dort Bilder aller Ansichten.
final _shots = Platform.environment["HAZELNUT_SHOTS"];

class _Storage implements SecureStorageService {
  @override
  Future<String> getToken(String key) async => switch (key) { "userId" => "synx", "username" => "synx", _ => "" };
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Db implements DatabaseService {
  final List<ChatModel> chats = [];
  final List<MessageModel> messages = [];
  final Map<int, List<String>> members = {};
  final List<int> read = [];

  @override
  Future<List<ChatModel>> loadAllChats() async => [...chats];
  @override
  Future<List<MessageModel>> loadMessages({int? chatId}) async =>
      [for (final m in messages) if (chatId == null || m.chatId == chatId) m];
  @override
  Future<List<UserModel>> getUsersForChat(int chatId) async => [
    for (final name in members[chatId] ?? const <String>[])
      UserModel(userId: name, username: name, joinedTimestamp: "", lastSeen: ""),
  ];
  @override
  Future<void> insertMessageIntoDb(MessageModel message) async => messages.add(message);
  @override
  Future<int> markChatRead(int chatId, String ownUserId) async {
    read.add(chatId);
    var changed = 0;
    for (final (i, m) in messages.indexed) {
      if (m.chatId != chatId || m.senderId == ownUserId || m.status != 0) continue;
      messages[i] = MessageModel.fromJson({...m.exportJson(), "status": 1});
      changed++;
    }
    return changed;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Socket implements WebSocketService {
  final List<Map<String, dynamic>> sent = [];
  @override
  bool isConnected = true;
  @override
  bool isAuthReady = true;
  @override
  bool isIncompatible = false;
  @override
  Future<void> connect() async {}
  @override
  Future<void> close(bool forceClose) async {}
  @override
  Future<void> sendReadReceipts() async {}
  @override
  Future<void> sendMessage(String raw) async => sent.add(jsonDecode(raw));
  @override
  Future<void> sendRaw(String raw) async => sent.add(jsonDecode(raw));
  @override
  dynamic noSuchMethod(Invocation i) => null; // Setter der Sitzung
}

class _Shell extends DesktopShell {
  _Shell(super.preferences);
  bool autostart = false;
  bool inFront = true;
  @override
  Future<bool> isInFront() async => inFront;
  @override
  Future<bool> isAutostart() async => autostart;
  @override
  Future<void> setAutostart(bool value) async => autostart = value;
  @override
  Future<void> notify({required int chatId, required String title, required String body}) async {}
}

class _App {
  _App(this.tester, this.session, this.db, this.socket);
  final WidgetTester tester;
  final DesktopSession session;
  final _Db db;
  final _Socket socket;

  void emit(String event, [Object? data]) => session.deps.webSocketBus.emit(event, data);

  Future<void> command(LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) async {
    if (_shots == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey("shot")));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File("$_shots/$name.png").writeAsBytes(bytes!.buffer.asUint8List());
    });
  }
}

String _today(String time) {
  final now = DateTime.now();
  final [h, m] = time.split(":").map(int.parse).toList();
  return DateTime(now.year, now.month, now.day, h, m).toUtc().toIso8601String();
}

void _addChat(_Db db, String name, String password, List<String> others, List<(String, String, String, int)> messages) {
  final id = db.chats.length + 1;
  db.chats.add(ChatModel(chatId: id, chatName: name, chatAuth: password, createdById: "synx", createdByName: "synx",
      createdTimestamp: "2026-01-01T00:00:00.000Z"));
  db.members[id] = others;
  for (final (sender, text, time, status) in messages) {
    db.messages.add(MessageModel(messageId: "$id-${db.messages.length}", chatId: id, text: text, senderId: sender,
        senderName: sender, sentTimestamp: _today(time), receivedTimestamp: "", pending: 0, status: status));
  }
}

Future<_App> _open(WidgetTester tester, {Size size = const Size(1280, 800), bool dark = true, bool registered = true, bool empty = false}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({"setupComplete": registered});
  PackageInfo.setMockInitialValues(
      appName: "hazelnut", packageName: "hazelnut", version: "1.0.2", buildNumber: "1", buildSignature: "");

  final db = _Db();
  if (!empty) {
    // Beispieldaten des Entwurfs
    _addChat(db, "Projekt Hazelnut", "nuss-knacker-42", ["mara", "jonas", "lena"], [
      ("mara", "Der Server läuft wieder, ich habe ihn vorhin neu gestartet.", "18:02", 1),
      ("mara", "Schaut mal, ob eure Nachrichten durchkommen.", "18:02", 1),
      ("synx", "Bei mir kommt alles an.", "18:04", 2),
      ("jonas", "Hier auch. Wie weit ist die Desktop-App?", "18:11", 1),
      ("synx", "Der Handshake klappt unter Windows schon. Als Nächstes kommt die Oberfläche, mit Chatliste links und dem offenen Chat daneben.", "18:14", 2),
      ("synx", "Danach teste ich Linux.", "18:14", 2),
      ("lena", "Linux nehme ich gern, sag Bescheid, wenn es etwas zum Ausprobieren gibt.", "18:20", 1),
      ("synx", "Mache ich.", "18:21", 1),
    ]);
    _addChat(db, "LAN-Abend", "kabelsalat", ["jonas", "tim"], [
      ("tim", "Freitag ab 19 Uhr bei mir?", "17:40", 0),
      ("jonas", "Passt.", "17:52", 0),
      ("tim", "Bringt jemand einen Switch mit?", "17:55", 0),
    ]);
    _addChat(db, "Wandergruppe", "gipfelkreuz", ["lena", "mara"], [
      ("lena", "Am Sonntag soll es trocken bleiben.", "15:31", 1),
      ("synx", "Dann nehmen wir die lange Runde.", "15:34", 2),
    ]);
    _addChat(db, "Familie", "", ["oma", "ben"], [("ben", "Wer holt Oma ab?", "13:08", 0)]);
    _addChat(db, "Testchat", "test", [], [("synx", "Test vom PC", "11:47", 0)]);
  }

  final socket = _Socket()..isAuthReady = registered;
  final session = DesktopSession(
    AppDependencies(
      secureStorageService: _Storage(),
      prefsService: await PreferencesService.create(),
      databaseService: db,
      webSocketService: socket,
      webSocketBus: WebSocketBus(),
      loadingService: LoadingService(),
    ),
    _Shell(DesktopPreferences(await SharedPreferences.getInstance())),
  );
  addTearDown(session.dispose);
  await tester.pumpWidget(RepaintBoundary(
    key: const ValueKey("shot"),
    child: DesktopApp(
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      start: () async {
        await session.start("ws://nirgends");
        return session;
      },
    ),
  ));
  await tester.pumpAndSettle();
  session.frames.add(sent: true, json: {"type": "ping"}, bytes: 15); // stellt den Verbindungsstatus
  await tester.pumpAndSettle();
  return _App(tester, session, db, socket);
}

Finder _message() => find.widgetWithText(TextField, "Nachricht schreiben");

void main() {
  // Echte Schriften, denn die Testschrift ist viel breiter
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final font in jsonDecode(await rootBundle.loadString("FontManifest.json")) as List) {
      final loader = FontLoader(font["family"]);
      for (final f in font["fonts"] as List) {
        loader.addFont(rootBundle.load(f["asset"]));
      }
      await loader.load();
    }
  });

  testWidgets("Chat öffnen, Enter sendet, Umschalt+Enter macht eine neue Zeile", (tester) async {
    final app = await _open(tester);
    expect(find.text("Wähle links einen Chat aus."), findsOneWidget);
    expect(app.db.read, isEmpty);

    await tester.tap(find.text("LAN-Abend"));
    await tester.pumpAndSettle();
    expect(app.db.read, contains(2)); // sichtbar im Vordergrund heißt gelesen
    expect(find.text("3 Mitglieder"), findsOneWidget);
    expect(find.text("synx (du)"), findsOneWidget);

    await tester.enterText(_message(), "Ich");
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(app.socket.sent.where((m) => m["header"] == "new_message"), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(app.socket.sent.where((m) => m["header"] == "new_message"), hasLength(1));
    expect(app.db.messages.last.text, "Ich");
    expect(tester.widget<TextField>(_message()).controller!.text, isEmpty);
  });

  testWidgets("Hinter anderen Fenstern gilt ein offener Chat nicht als gelesen", (tester) async {
    final app = await _open(tester);
    final shell = app.session.shell as _Shell..inFront = false;
    await tester.tap(find.text("LAN-Abend"));
    await tester.pumpAndSettle();
    expect(app.db.read, isEmpty);

    shell
      ..inFront = true
      ..onWindowEvent("focus");
    await tester.pumpAndSettle();
    expect(app.db.read, contains(2));
  });

  testWidgets("Entwürfe bleiben je Chat erhalten", (tester) async {
    await _open(tester);
    await tester.tap(find.text("LAN-Abend"));
    await tester.pumpAndSettle();
    await tester.enterText(_message(), "halb fertig");
    await tester.tap(find.text("Familie"));
    await tester.pumpAndSettle();
    expect(find.text("halb fertig"), findsNothing);
    expect(find.text("Auf diesem Gerät nicht gespeichert."), findsOneWidget);
    await tester.tap(find.text("LAN-Abend"));
    await tester.pumpAndSettle();
    expect(find.text("halb fertig"), findsOneWidget);
  });

  testWidgets("Tastenkürzel: Suche, Erstellen, Beitreten, Debug, Esc", (tester) async {
    final app = await _open(tester);
    await app.command(LogicalKeyboardKey.keyK);
    await tester.enterText(find.widgetWithText(TextField, "Suchen"), "wander");
    await tester.pumpAndSettle();
    expect(find.text("Familie"), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text("Familie"), findsOneWidget);

    await app.command(LogicalKeyboardKey.keyD);
    expect(find.text("Debug-Ansicht"), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text("Debug-Ansicht"), findsNothing);

    await app.command(LogicalKeyboardKey.keyJ);
    expect(find.text("Name und Passwort bekommst du von einem Mitglied."), findsOneWidget);
    await app.command(LogicalKeyboardKey.keyN); // kein zweiter Dialog über dem ersten
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets("Erstellen: Dialog schließt erst mit der Antwort und öffnet den Chat", (tester) async {
    final app = await _open(tester);
    await app.command(LogicalKeyboardKey.keyN);
    final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(fields.first, "Neu");
    await tester.enterText(fields.last, "pw");
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(app.socket.sent.last["header"], "create_chat");
    expect(app.socket.sent.last["body"]["chatName"], "Neu");
    app.emit("SHOW_SNACKBAR", {"severity": "warning", "title": "Chatname schon vergeben"});
    app.session.container.read(loadingServiceProvider).hide();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("Chatname schon vergeben"), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);

    app.emit("CHAT_CREATED", 3);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byType(Dialog), findsNothing);
    expect(app.session.openChat.value, 3);
    await tester.pump(const Duration(seconds: 6)); // Hinweis verschwindet
    expect(find.text("Chatname schon vergeben"), findsNothing);
  });

  testWidgets("Konto löschen fragt nach und braucht eine Verbindung", (tester) async {
    final app = await _open(tester);
    await tester.tap(find.byTooltip("Einstellungen"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Konto löschen"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Abbrechen"));
    await tester.pumpAndSettle();
    expect(app.socket.sent.where((m) => m["header"] == "delete_account"), isEmpty);

    app.socket.isAuthReady = false;
    await tester.tap(find.text("Konto löschen"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Löschen"));
    await tester.pump(const Duration(seconds: 1));
    expect(app.socket.sent.where((m) => m["header"] == "delete_account"), isEmpty);
    expect(find.textContaining("Keine Verbindung zum Server"), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    app.socket.isAuthReady = true;
    await tester.tap(find.text("Konto löschen"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Löschen"));
    await tester.pump(const Duration(seconds: 1));
    expect(app.socket.sent.last["header"], "delete_account");
    app.session.container.read(loadingServiceProvider).hide();
    app.emit("USER_SIGNED_OUT", {});
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text("Willkommen bei Hazelnut"), findsOneWidget);
  });

  testWidgets("Einrichtung: ein Schritt, ohne Push", (tester) async {
    final app = await _open(tester, registered: false, empty: true);
    expect(find.text("Mit dem Server verbunden"), findsOneWidget);
    await app.shot("einrichtung");
    await tester.enterText(find.byType(TextField), "synx");
    await tester.pump();
    await tester.tap(find.text("Loslegen"));
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.socket.sent.single["header"], "auth_request");
    expect(app.socket.sent.single["body"], {"type": "signup", "username": "synx", "notifications": false});
    app.session.container.read(loadingServiceProvider).hide();
    app.emit("REGISTERED");
    await tester.pumpAndSettle();
    expect(find.text("Noch keine Chats"), findsOneWidget);
  });

  testWidgets("Kontextmenü öffnet und schließt in höchstens 50 ms, die Aktion läuft sofort", (tester) async {
    await _open(tester);
    var runs = 0;
    Future<void> open() async {
      showMenuAt(tester.element(find.byType(Scaffold).first), const Offset(300, 300), [
        (label: "Erster", shortcut: null, run: () => runs++),
        (label: "Zweiter", shortcut: null, run: () => runs += 10),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.widget<FadeTransition>(find.ancestor(of: find.text("Zweiter"), matching: find.byType(FadeTransition)).first).opacity.value, 1);
    }

    await open();
    await tester.tap(find.text("Erster"));
    await tester.idle();
    expect(runs, 1); // noch vor dem nächsten Bild
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 51));
    await tester.pump();
    expect(find.text("Erster"), findsNothing);

    await open();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text("Erster"), findsNothing);
    expect(runs, 1);

    await open();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(runs, 11);
  });

  testWidgets("Beenden: Fenster sofort weg, Aufräumen hat eine Obergrenze", (tester) async {
    final calls = <String>[];
    const channel = MethodChannel("window_manager");
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final shell = DesktopShell(DesktopPreferences(await SharedPreferences.getInstance()));
    shell.onQuit = () {
      calls.add("aufräumen");
      return Completer<void>().future; // hängt
    };
    shell.quit();
    await tester.pump(const Duration(milliseconds: 1));
    expect(calls, ["setTitle", "hide", "aufräumen"]);
    await tester.pump(const Duration(milliseconds: 800));
    expect(calls.last, "destroy");
  });

  group("Update-Hinweis", () {
    // Meldet die App an und liefert die abgefragten Adressen
    Future<List<String>> login(WidgetTester tester, Future<http.Response> Function() answer) async {
      final urls = <String>[];
      await http.runWithClient(() async {
        final app = await _open(tester);
        app.emit("AUTHENTICATED");
        await tester.pumpAndSettle();
      }, () => MockClient((request) {
        urls.add("${request.url}");
        return answer();
      }));
      return urls;
    }

    testWidgets("neuere Windows-Version öffnet die Download-Seite", (tester) async {
      final opened = <Object?>[];
      const channel = MethodChannel("hazelnut/open_url");
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => opened.add(call.arguments));
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

      final urls = await login(tester, () async => http.Response('{"version": "1.0.3"}', 200));
      expect(urls, ["https://hazelnut.synxrhyme.com/windows/latest.json"]);
      expect(find.text("Update verfügbar"), findsOneWidget);
      await tester.tap(find.text("Herunterladen"));
      await tester.pumpAndSettle();
      expect(opened, ["https://hazelnut.synxrhyme.com/download?platform=windows"]);
    });

    final silent = <String, Future<http.Response> Function()>{
      "gleiche Version": () async => http.Response('{"version": "1.0.2"}', 200),
      "noch kein Windows-Release": () async => http.Response("Not found", 404),
      "kaputte Antwort": () async => http.Response("<html>", 200),
      "kein Netz": () async => throw http.ClientException("offline"),
    };
    for (final MapEntry(key: name, value: answer) in silent.entries) {
      testWidgets("kein Hinweis: $name", (tester) async {
        expect(await login(tester, answer), hasLength(1));
        expect(find.byType(Dialog), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets("Rechtsklick auf Chat und Nachricht", (tester) async {
    final app = await _open(tester);
    await tester.tap(find.text("LAN-Abend"), buttons: 2);
    await tester.pumpAndSettle();
    await app.shot("rechtsklick");
    await tester.tap(find.text("Als gelesen markieren"));
    await tester.pumpAndSettle();
    expect(app.db.read, [2]);
    expect(app.session.openChat.value, isNull);

    await tester.tap(find.text("Familie"), buttons: 2);
    await tester.pumpAndSettle();
    expect(find.text("Chat-Passwort kopieren"), findsNothing); // hier unbekannt
    await tester.tap(find.text("Mitglieder anzeigen"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Wer holt Oma ab?"), buttons: 2);
    await tester.pumpAndSettle();
    expect(find.text("Text kopieren"), findsOneWidget);
  });

  for (final dark in [true, false]) {
    final mode = dark ? "dunkel" : "hell";
    testWidgets("Ansichten $mode passen in jede Fenstergröße", (tester) async {
      final app = await _open(tester, dark: dark);
      await tester.tap(find.text("Projekt Hazelnut"));
      await tester.pumpAndSettle();
      await app.shot("haupt_$mode");

      await tester.tap(find.byTooltip("Chat erstellen oder beitreten"));
      await tester.pumpAndSettle();
      await app.shot("plusmenue_$mode");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await app.command(LogicalKeyboardKey.keyN);
      await app.shot("erstellen_$mode");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip("Einstellungen"));
      await tester.pumpAndSettle();
      for (final tab in ["Konto", "Benachrichtigungen", "Start und Fenster", "Über Hazelnut"]) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        await app.shot("einstellungen_${tab.split(" ").first.toLowerCase()}_$mode");
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      app.session.frames
        ..add(sent: true, json: {"type": "key_exchange", "publicKey": "x", "authSignature": "y", "version": "1.0.2"}, bytes: 1842)
        ..add(sent: false, json: {"header": "handshake_response", "statusCode": 0, "version": "1.0.2"}, bytes: 118)
        ..add(sent: true, json: {"header": "auth", "body": {"type": "login", "userId": "1", "authToken": "z"}}, bytes: 402)
        ..add(sent: false, json: {"header": "auth_response", "statusCode": 0}, bytes: 164);
      await app.command(LogicalKeyboardKey.keyD);
      await tester.tap(find.text("auth"));
      await tester.pumpAndSettle();
      await app.shot("debug_$mode");

      for (final size in const [Size(1080, 700), Size(860, 700), Size(640, 700), Size(480, 560)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await app.shot("schmal_${size.width.toInt()}_$mode");
        await tester.tap(find.byTooltip("Einstellungen"));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });
  }
}
