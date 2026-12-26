import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/device_key_service.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/models.dart';

final _key = Uint8List(32);
final _crypto = CryptoService();

class _Db implements DatabaseService {
  final Map<String, MessageModel> rows = {};

  void add(String id, {String? text}) => rows[id] = MessageModel(
      messageId: id, chatId: 1, text: text ?? id, senderId: "u", senderName: "U",
      sentTimestamp: "", receivedTimestamp: "", pending: 1);

  List<String> unconfirmedReads = [];

  @override
  Future<List<String>> getUnconfirmedReads(String ownUserId) async => unconfirmedReads;

  List<String> get pending => [for (final m in rows.values) if (m.pending == 1) m.messageId];

  @override
  Future<List<MessageModel>?> getPendingMessages() async {
    final p = rows.values.where((m) => m.pending == 1).toList();
    return p.isEmpty ? null : p;
  }

  @override
  Future<void> markMessageSent(String messageId) async => rows[messageId]?.pending = 0;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Storage implements SecureStorageService {
  @override
  Future<String> getToken(String key) async => key;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Prefs implements PreferencesService {
  @override
  Future<bool?> getBool(String key) async => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _DeviceKey implements DeviceKeyService {
  @override
  Future<Map<String, String>> proof(Uint8List sessionKey, String userId) async =>
      {"deviceKey": "K", "deviceSignature": "${base64Encode(sessionKey)}|$userId"};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Kein echter Schlüsselaustausch: fester Session-Key, der Server antwortet sofort.
class _Handshake implements WebSocketHandshake {
  late Function(String) _send;
  @override
  void setSendMessage(Function(String) sendMessage) => _send = sendMessage;
  @override
  String appVersion = "1.0.2";
  @override
  Future<void> initiate() async => _send(jsonEncode({"type": "key_exchange"}));
  @override
  Uint8List? getSessionKey() => _key;
  @override
  void reset() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Verhält sich wie der Hazelnut-Server: nacheinander abarbeiten, bei "gift" Verbindung schließen.
class _Server {
  late HttpServer http;
  final List<String> received = [];
  final List<List<dynamic>> reads = [];
  Map<String, dynamic>? refresh;
  final List<String> chats = [];
  int logins = 0;
  int connections = 0;
  Map<String, dynamic> handshakeResponse = {"statusCode": 0}; // ohne version, wie Server vor dem Abgleich
  int open = 0;
  int maxUnanswered = 0;
  bool answer = true;
  bool replay = false; // jeden Frame doppelt schicken

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      open++;
      connections++;
      var closed = false;
      var unanswered = 0;
      Future<void> reply(Map<String, dynamic> m) async {
        final enc = await _crypto.encryptAES(_key, jsonEncode(m));
        if (!closed) ws.add(jsonEncode(enc));
        if (!closed && replay) ws.add(jsonEncode(enc));
      }

      ws.listen((raw) async {
        final frame = jsonDecode(raw as String);
        if (frame["type"] == "ping") return ws.add(jsonEncode({"type": "pong"}));
        if (frame["type"] == "key_exchange") return reply({"header": "handshake_response", ...handshakeResponse});
        final msg = jsonDecode(await _crypto.decryptAES(_key, Map<String, dynamic>.from(frame)));
        if (closed) return;
        if (msg["header"] == "auth") {
          logins++;
          return reply({"header": "auth_response", "statusCode": 0});
        }
        if (msg["header"] == "refresh_request") refresh = msg["body"];
        if (msg["header"] == "create_chat") chats.add(msg["body"]["chatName"]); // bleibt unbeantwortet
        if (msg["header"] == "read_message") reads.add(msg["body"]["messageIds"]);
        if (msg["header"] != "new_message") return;
        if (msg["body"]["text"] == "gift") {
          closed = true;
          await ws.close();
          return;
        }
        received.add(msg["body"]["messageId"]);
        if (msg["body"]["text"] == "fremd") {
          return reply({"header": "message_response", "statusCode": 400, "body": {"messageId": msg["body"]["messageId"]}});
        }
        unanswered++;
        if (unanswered > maxUnanswered) maxUnanswered = unanswered;
        if (!answer) return;
        await Future.delayed(const Duration(milliseconds: 5));
        unanswered--;
        await reply({"header": "message_response", "statusCode": 0, "body": {"messageId": msg["body"]["messageId"]}});
      }, onDone: () { closed = true; open--; });
    });
  }
}

Future<void> _until(bool Function() ok, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!ok() && DateTime.now().isBefore(end)) {
    await Future.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late _Server server;
  late _Db db;
  late WebSocketService service;

  setUp(() async {
    server = _Server();
    await server.start();
    db = _Db();
    final bus = WebSocketBus();
    service = WebSocketService(
      webSocketBus: bus, secureStorage: _Storage(), preferences: _Prefs(),
      databaseService: db, handshake: _Handshake(), cryptoService: _crypto, deviceKey: _DeviceKey(),
    );
    bus.on("AUTHENTICATE").listen((_) => service.sendRaw(jsonEncode({"header": "auth", "body": {}})));
    service.setUrl("ws://127.0.0.1:${server.http.port}");
  });

  tearDown(() async {
    await service.close(true);
    await server.http.close(force: true);
  });

  test("300 Offline-Nachrichten kommen einzeln, vollständig und in Reihenfolge an", () async {
    final ids = List.generate(300, (i) => "m$i");
    ids.forEach(db.add);
    await service.connect();
    await _until(() => db.pending.isEmpty);
    expect(server.received, ids);
    expect(db.pending, isEmpty);
    expect(server.maxUnanswered, 1);
  });

  test("vom Server abgelehnte Nachricht blockiert die folgenden nicht und führt zu keiner Reconnect-Schleife", () async {
    db.add("a");
    db.add("b", text: "gift");
    db.add("c");
    await service.connect();
    await _until(() => server.logins >= 4);
    await _until(() => service.isAuthReady);
    expect(server.received.toSet(), {"a", "c"});
    expect(db.pending, ["b"]);

    final logins = server.logins;
    await Future.delayed(const Duration(seconds: 5));
    expect(server.logins, logins);

    // Neue Nachrichten gehen weiter raus
    db.add("d");
    await service.sendMessage(jsonEncode({"header": "new_message", "body": {}}));
    await _until(() => server.received.contains("d"), seconds: 3);
    expect(server.received, contains("d"));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test("abgelehnt mit Statuscode: nächste Nachricht folgt ohne Reconnect", () async {
    db.add("a", text: "fremd");
    db.add("b");
    await service.connect();
    await _until(() => !db.pending.contains("b"), seconds: 5);
    expect(server.received, ["a", "b"]);
    expect(db.pending, ["a"]);
    expect(server.logins, 1);
  });

  test("zu große Nachricht wird nie gesendet", () async {
    db.add("gross", text: "x" * 9000);
    db.add("klein");
    await service.connect();
    await _until(() => server.received.contains("klein"), seconds: 5);
    expect(server.received, ["klein"]);
    expect(service.isAuthReady, isTrue);
  });

  test("Verbindungsabbruch vor der Bestätigung: Nachricht wird nach dem Reconnect erneut gesendet", () async {
    server.answer = false;
    db.add("a");
    await service.connect();
    await _until(() => server.received.isNotEmpty);
    server.answer = true;
    await service.close(false);
    await _until(() => db.pending.isEmpty, seconds: 10);
    expect(server.received, ["a", "a"]);
    expect(server.open, 1);
  });

  test("erneut eingespielte Frames werden verworfen", () async {
    server.replay = true;
    final headers = <String>[];
    service.onMessage = (data) => headers.add(data["header"]);
    db.add("a");
    db.add("b");
    await service.connect();
    await _until(() => db.pending.isEmpty, seconds: 5);
    await Future.delayed(const Duration(milliseconds: 200));
    expect(server.logins, 1);
    expect(headers, ["message_response", "message_response"]);
  });

  test("refresh_request trägt die Unterschrift des Geräteschlüssels für diese Verbindung", () async {
    await service.connect();
    await _until(() => service.isAuthReady);
    await service.sendRaw(jsonEncode({"header": "refresh_request", "body": {"userId": "u1"}}));
    await _until(() => server.refresh != null, seconds: 5);
    expect(server.refresh, {"userId": "u1", "deviceKey": "K", "deviceSignature": "${base64Encode(_key)}|u1"});
  });

  for (final response in [
    {"statusCode": 8, "version": "2.0.0"},
    {"statusCode": 0, "version": "2.0.0"}, // Server prüft nicht selbst
  ]) {
    test("andere Hauptversion $response: kein Login, kein Reconnect", () async {
      server.handshakeResponse = response;
      final versions = [];
      service.webSocketBus.on("VERSION_INCOMPATIBLE").listen(versions.add);
      await service.connect();
      await Future.delayed(const Duration(seconds: 4)); // länger als das Reconnect-Intervall
      expect(versions, ["2.0.0"]);
      expect(service.isIncompatible, isTrue);
      expect(server.logins, 0);
      expect(server.connections, 1);
    });
  }

  test("gleiche Hauptversion verbindet sich", () async {
    server.handshakeResponse = {"statusCode": 0, "version": "1.9.0"};
    await service.connect();
    await _until(() => service.isAuthReady, seconds: 5);
    expect(service.isAuthReady, isTrue);
  });

  String createChat(String name) => jsonEncode({"header": "create_chat", "body": {"chatName": name}});

  test("aufgegebene Chat-Erstellung geht nach dem Verbinden nicht doch noch raus", () async {
    await service.sendMessage(createChat("alt"));
    service.abandonRequest();
    await service.sendMessage(createChat("neu"));
    await service.connect();
    await _until(() => server.chats.isNotEmpty, seconds: 5);
    expect(server.chats, ["neu"]);
  });

  test("unbeantwortete Anfrage: neue Verbindung statt der alten", () async {
    await service.connect();
    await _until(() => service.isAuthReady);
    await service.sendMessage(createChat("a"));
    await _until(() => server.chats.isNotEmpty, seconds: 5);
    service.abandonRequest();
    expect(service.isAuthReady, isFalse);
    await _until(() => service.isAuthReady, seconds: 10);
    expect(server.logins, 2);
    expect(server.chats, ["a"]);
  });

  test("Lesebestätigungen: offline nichts senden, danach in Paketen unter dem Frame-Limit", () async {
    db.unconfirmedReads = List.generate(250, (i) => "0190a000-0000-7000-8000-${"$i".padLeft(12, "0")}");
    await service.sendReadReceipts();
    await service.connect();
    await _until(() => service.isAuthReady);
    expect(server.reads, isEmpty);

    await service.sendReadReceipts();
    await _until(() => server.reads.length >= 3, seconds: 5);
    expect([for (final r in server.reads) r.length], [100, 100, 50]);
    expect(server.reads.expand((r) => r), db.unconfirmedReads);
  });
}
