import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/device_key_service.dart';
import 'package:hazelnut_logic/frame_log.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';
import 'package:hazelnut_shared/status_codes.dart';

class WebSocketService {
  final SecureStorageService secureStorage;
  final PreferencesService preferences;
  final WebSocketBus webSocketBus;
  final DatabaseService databaseService;
  final WebSocketHandshake handshake;
  final CryptoService cryptoService;
  final DeviceKeyService deviceKey;

  WebSocketService({
    required this.webSocketBus,
    required this.secureStorage,
    required this.preferences,
    required this.databaseService,
    required this.handshake,
    required this.cryptoService,
    required this.deviceKey,
  });

  void Function(Map<String, dynamic>)? onMessage;

  /// Für die Debug-Ansicht am Desktop, sonst null.
  FrameLog? frameLog;

  // IVs der laufenden Verbindung: ein bekannter IV ist ein erneut eingespieltes Paket
  final Set<String> _seenIvs = {};

  WebSocket? _socket;
  String? _url;

  Uint8List? get sessionKey => handshake.getSessionKey();

  bool _forceClosed = false;
  bool _connected   = false;
  bool _connecting  = false;

  bool get isConnected => _connected;
  bool get isAuthReady => _authReady;

  /// Hauptversion von App und Server verschieden: getrennt, kein Reconnect bis zum Neustart.
  bool get isIncompatible => _incompatible;
  bool _incompatible = false;

  // Zwei getrennte Queues: Raw-Nachrichten bekommen nie Auth-Header,
  // Auth-Nachrichten immer – sie dürfen nicht vermischt werden.
  final Queue<String> _rawQueue  = Queue<String>();
  final Queue<String> _authQueue = Queue<String>();

  bool _transportReady = false;
  bool _authReady = false;

  set transportReady(bool value) => _transportReady = value;

  set authReady(bool value) {
    _authReady = value;
    if (!value) _inFlightId = null;
    if (_authReady) _flushQueues();
  }

  // Der Server verwirft größere Frames (maxPayload 10 KB)
  static const int maxFrameBytes = 10 * 1024;
  static const int _maxRejections = 3;

  // Outbox: pending-Nachrichten aus msg.db, immer nur eine unbestätigte unterwegs
  String? _inFlightId;
  DateTime? _inFlightSince;
  bool _sendingPending = false;
  bool _sendPendingAgain = false;
  // Wie oft der Server bei einer Nachricht die Verbindung geschlossen hat (nur bis zum App-Neustart)
  final Map<String, int> _rejections = {};

  Timer? _reconnectTimer;
  Timer? _pingTimer;
  DateTime? _lastPongTime;

  void setUrl(String url) => _url = url;

  // ── Private: roher Socket-Schreiber ──────────────────────────────────────
  // Kein Encrypt, kein Auth. Wird ausschließlich vom Handshake genutzt.
  void _sendPlain(dynamic data) {
    _socket?.add(data);
    if (frameLog != null) frameLog!.add(sent: true, json: jsonDecode(data), bytes: (data as String).length);
  }

  // ── Private: verschlüsseln + direkt senden ───────────────────────────────
  // Kein Queue-Check, kein Auth. Interner Basisbaustein für sendRaw/sendMessage.
  // false = Frame zu groß, wird nie gesendet.
  Future<bool> _sendEncrypted(String raw) async {
    final socket = _socket;
    final key = handshake.getSessionKey();
    if (socket == null || !_connected || key == null) return true;

    // Erst hier unterschreiben: die Unterschrift gilt nur für den Session-Key dieser Verbindung
    final msg = jsonDecode(raw) as Map<String, dynamic>;
    if (msg["header"] == "auth_request" || msg["header"] == "refresh_request") {
      (msg["body"] as Map<String, dynamic>).addAll(await deviceKey.proof(key, msg["body"]["userId"] ?? ""));
      raw = jsonEncode(msg);
    }

    final frame = jsonEncode(await cryptoService.encryptAES(key, raw));
    if (frame.length > maxFrameBytes) {
      debugPrint("[WebSocket] Frame zu groß (${frame.length} Bytes), nicht gesendet");
      return false;
    }
    // Reconnect während des Verschlüsselns: Key passt nicht mehr zum neuen Socket
    if (identical(socket, _socket)) {
      socket.add(frame);
      frameLog?.add(sent: true, json: jsonDecode(raw), bytes: frame.length);
    }
    return true;
  }

  // ── Public: verschlüsselt senden, kein Auth-Header ───────────────────────
  // Für Nachrichten, die keinen authToken/userId brauchen (z. B. Registration,
  // wo der User noch kein Token hat).
  Future<void> sendRaw(String raw) async {
    if (!_connected || !_transportReady || _forceClosed) {
      if (!_rawQueue.contains(raw)) _rawQueue.addLast(raw);
      return;
    }
    await _sendEncrypted(raw);
  }

  // ── Public: Auth-Header anhängen, verschlüsselt senden ───────────────────
  // Für alle normalen App-Nachrichten nach dem Login. Hängt authToken und
  // userId aus dem SecureStorage an bevor verschlüsselt wird.
  Future<void> sendMessage(String raw) async {
    // new_message liegt als pending in msg.db und geht immer von dort raus
    if (jsonDecode(raw)["header"] == "new_message") return _sendNextPending();

    if (!_connected || !_transportReady || !_authReady || _forceClosed) {
      if (!_authQueue.contains(raw)) _authQueue.addLast(raw);
      return;
    }
    await _sendWithAuth(raw);
  }

  Future<bool> _sendWithAuth(String raw) async {
    final msg = jsonDecode(raw) as Map<String, dynamic>;
    msg["authToken"] = await secureStorage.getToken("authToken");
    msg["userId"]    = await secureStorage.getToken("userId");
    return _sendEncrypted(jsonEncode(msg));
  }

  // Meldet gelesene, noch unbestätigte Nachrichten. Offline passiert nichts:
  // nach dem Login stößt sync_messages_response den Versand erneut an.
  Future<void> sendReadReceipts() async {
    if (!_authReady) return;
    final ids = await databaseService.getUnconfirmedReads(await secureStorage.getToken("userId"));
    // 100 IDs passen sicher in einen 10-KB-Frame
    for (var i = 0; i < ids.length; i += 100) {
      await sendMessage(jsonEncode({
        "header": "read_message",
        "body":   { "messageIds": ids.skip(i).take(100).toList() },
      }));
    }
  }

  static const _loaderHeaders = {"create_chat", "join_chat", "delete_account", "auth_request"};

  /// Aktion mit Loader blieb unbeantwortet: nicht später doch noch senden und neu verbinden,
  /// denn nach einem Netzwechsel ist der alte Socket oft tot (der Ping merkt das erst nach > 30 s).
  void abandonRequest() {
    bool isLoaderAction(String raw) => _loaderHeaders.contains(jsonDecode(raw)["header"]);
    _authQueue.removeWhere(isLoaderAction);
    _rawQueue.removeWhere(isLoaderAction);

    final socket = _socket;
    if (socket == null || !_transportReady) return; // Verbindungsaufbau läuft noch
    socket.close();
    _onDisconnected(socket);
  }

  // ── Queue-Flush ───────────────────────────────────────────────────────────
  Future<void> _flushQueues() async {
    // Liegengebliebene Logins/Refreshes sind nach dem Login überholt; der Server
    // würde bei ihnen die Verbindung schließen
    _rawQueue.clear();

    // Auth-Queue: Auth-Header anhängen, dann verschlüsselt senden
    while (_authQueue.isNotEmpty && _authReady && _connected) {
      await _sendWithAuth(_authQueue.removeFirst());
    }

    await _sendNextPending();
  }

  // ── Outbox ────────────────────────────────────────────────────────────────
  // Sendet die nächste pending-Nachricht. Weiter geht es mit message_response,
  // nach dem nächsten Login oder spätestens mit dem Ping-Timer.
  Future<void> _sendNextPending() async {
    if (_sendingPending) {
      _sendPendingAgain = true;
      return;
    }
    if (!_authReady || _inFlightId != null) return;

    _sendingPending = true;
    try {
      final pending = (await databaseService.getPendingMessages() ?? [])
          .where((m) => (_rejections[m.messageId] ?? 0) < _maxRejections)
          .toList();
      if (pending.isEmpty || !_authReady) return;

      // Abgelehnte zuletzt, damit sie die anderen nicht blockieren
      final next = pending.firstWhere((m) => !_rejections.containsKey(m.messageId), orElse: () => pending.first);
      _inFlightId = next.messageId;
      _inFlightSince = DateTime.now();

      if (!await _sendWithAuth(jsonEncode({"header": "new_message", "body": next.exportJson()}))) {
        _rejections[next.messageId] = _maxRejections;
        _inFlightId = null;
        _sendPendingAgain = true;
      }
    } catch (e) {
      debugPrint("[WebSocket] Pending-Nachricht nicht gesendet: $e");
    } finally {
      _sendingPending = false;
      if (_sendPendingAgain) {
        _sendPendingAgain = false;
        unawaited(_sendNextPending());
      }
    }
  }

  Future<void> _handleMessageResponse(Map<String, dynamic> data) async {
    switch (data["statusCode"]) {
      case StatusCodes.SUCCESS:
        await databaseService.markMessageSent(data["body"]["messageId"]);
      case StatusCodes.MESSAGE_ID_TAKEN:
        await databaseService.replaceMessageId(data["body"]["oldMessageId"], data["body"]["newMessageId"]);
      case StatusCodes.CHAT_NOT_FOUND:
      case StatusCodes.NOT_CHAT_MEMBER:
        // Endgültig abgelehnt: in dieser Sitzung nicht erneut senden
        _rejections[data["body"]["messageId"]] = _maxRejections;
      default:
        return; // bleibt pending: Refresh → nächster Login, Serverfehler → Ping-Timer
    }
    _inFlightId = null;
    unawaited(_sendNextPending());
  }

  // ── Connect ───────────────────────────────────────────────────────────────
  Future<void> connect() async {
    if (_url == null || _connected || _connecting) return;
    _connecting = true;

    try {
      final socket = await WebSocket.connect(_url!).timeout(const Duration(seconds: 9));
      _socket     = socket;
      _seenIvs.clear();
      _connected  = true;
      _connecting = false;
      _forceClosed = false;

      // Handshake bekommt _sendPlain – kein Encrypt beim Schlüsselaustausch
      handshake.setSendMessage(_sendPlain);

      _stopReconnectLoop();
      _startPing();
      await handshake.initiate();

      // Ein alter Socket kann sich noch melden, wenn der neue schon steht → ignorieren
      socket.listen(
        (message) { if (identical(socket, _socket)) _onMessage(message); },
        onDone:       () => _onDisconnected(socket),
        onError:      (_) => _onDisconnected(socket),
        cancelOnError: false,
      );
    } catch (e) {
      debugPrint('[WebSocket] Connect failed: $e');
      _connected  = false;
      _connecting = false;
      _startReconnectLoop();
    }
  }

  // ── Empfangen ─────────────────────────────────────────────────────────────
  void _onMessage(dynamic message) async {
    try {
      final raw = message.toString();
      final Map<String, dynamic> rawData = jsonDecode(raw);
      if (rawData["type"] != "enc") frameLog?.add(sent: false, json: rawData, bytes: raw.length);

      if (rawData["type"] == "pong") {
        _lastPongTime = DateTime.now();
        return;
      }

      if (rawData["type"] == "key_exchange_response") {
        await handshake.handleResponse(rawData);
        await handshake.confirmKey({});
        return;
      }

      if (rawData["type"] == "enc") {
        final key = handshake.getSessionKey();
        if (key == null) return;

        final decrypted = await cryptoService.decryptAES(key, rawData);
        if (!_seenIvs.add(base64Encode(base64Decode(rawData["iv"])))) {
          debugPrint("[WebSocket] Wiederholtes Paket verworfen");
          return;
        }
        final json = jsonDecode(decrypted);
        frameLog?.add(sent: false, json: json, bytes: raw.length);
        await _handleDecrypted(json);
      }
    } catch (e) {
      debugPrint('[WebSocket] Error processing message (${message.toString()}): $e');
    }
  }

  Future<void> _handleDecrypted(Map<String, dynamic> data) async {
    switch (data["header"]) {
      case "handshake_response": {
        // Der Server prüft das auch, aber ältere (auch selbst gehostete) kennen den Abgleich noch nicht
        final String serverVersion = data["version"] ?? "1.0.0";
        _incompatible = data["statusCode"] == StatusCodes.VERSION_INCOMPATIBLE ||
            serverVersion.split(".").first != handshake.appVersion.split(".").first;
        if (_incompatible) {
          webSocketBus.emit("VERSION_INCOMPATIBLE", serverVersion);
          await close(true);
          break;
        }

        if (data["statusCode"] == StatusCodes.SUCCESS) {
          debugPrint("[WebSocket] Handshake erfolgreich, Verbindung gesichert");
          _transportReady = true;

          final bool setupComplete = await preferences.getBool("setupComplete") ?? false;

          if (setupComplete) {
            webSocketBus.emit("AUTHENTICATE", {});
            debugPrint("[WebSocket] authenticating");
          }

          else {
            debugPrint("[WebSocket] waiting for sign in");

            final Map<String, dynamic> authPayload = {
              "header": "auth",
              "body": { "type": "signup" }
            };

            await sendRaw(jsonEncode(authPayload));
            while (_rawQueue.isNotEmpty && _connected) {
              await _sendEncrypted(_rawQueue.removeFirst());
            }
          }
        }

        else {
          close(false);
        }

        break;
      }

      case "auth_response": {
        final statusCode = data["statusCode"];
        debugPrint("[WebSocket] Auth response: $statusCode");

        if (statusCode == StatusCodes.SUCCESS) {
          authReady = true;
          webSocketBus.emit("AUTHENTICATED", {});

          // Verpasste Nachrichten nachholen (Antwort: sync_messages_response in onMessage)
          sendMessage(jsonEncode({ "header": "sync_messages", "body": {} }));
        }

        else if (statusCode == StatusCodes.AUTH_USER_NOT_FOUND) {
          webSocketBus.emit("IVCRED_SIGNOUT", {});
        }

        else if (StatusCodes.needsTokenRefresh(statusCode)) {
          webSocketBus.emit('REFRESH_TOKEN', {});
        }

        else {
          debugPrint("[WebSocket] Unerwarteter Auth-Status: $statusCode");
        }

        break;
      }

      case "refresh_response": {
        final statusCode = data["statusCode"];
        debugPrint("[WebSocket] Refresh response: $statusCode");

        if (statusCode == StatusCodes.SUCCESS) {
          await secureStorage.saveToken("authToken", data["body"]["authToken"]);
          webSocketBus.emit("AUTHENTICATE", {});
        }

        else if (statusCode == StatusCodes.AUTH_USER_NOT_FOUND) {
          webSocketBus.emit("IVCRED_SIGNOUT", {});
        }

        else {
          debugPrint("[WebSocket] Refresh fehlgeschlagen: $statusCode");
          webSocketBus.emit("SHOW_SNACKBAR", {
            "severity": "error",
            "title": "Anmeldung abgelehnt: Dieses Gerät passt nicht zum Konto",
          });
        }

        break;
      }

      case "message_response": {
        await _handleMessageResponse(data);
        onMessage?.call(data);
        break;
      }

      default:
        onMessage?.call(data);
    }
  }

  // ── Ping ──────────────────────────────────────────────────────────────────
  void _startPing() {
    _pingTimer?.cancel();
    _lastPongTime = DateTime.now();

    _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_connected || _socket == null) return;

      final diff = DateTime.now().difference(_lastPongTime ?? DateTime.now());
      if (diff.inSeconds > 30) {
        final socket = _socket!;
        socket.close();
        _onDisconnected(socket);
        return;
      }

      // Antwort ausgeblieben oder Serverfehler: erneut senden (Server erkennt Wiederholungen)
      if (_inFlightId != null && DateTime.now().difference(_inFlightSince!).inSeconds >= 15) _inFlightId = null;
      _sendNextPending();

      try {
        _sendPlain(jsonEncode({"type": "ping"}));
      } catch (_) {}
    });
  }

  // ── Disconnect / Reconnect ────────────────────────────────────────────────
  void _onDisconnected(WebSocket socket) {
    if (_forceClosed || !identical(socket, _socket)) return;

    // Vom Server geschlossen, während eine Nachricht unterwegs war (z. B. Chat gelöscht)
    final id = _inFlightId;
    if (id != null && socket.closeCode == WebSocketStatus.noStatusReceived) {
      _rejections[id] = (_rejections[id] ?? 0) + 1;
    }

    _connected = false;
    _socket    = null;
    authReady = false;
    _transportReady = false;
    _pingTimer?.cancel();
    handshake.reset();

    webSocketBus.emit("DIS-AUTHENTICATE", {});
    _startReconnectLoop();
  }

  void _startReconnectLoop() {
    if (_reconnectTimer?.isActive ?? false || _forceClosed) return;
    _reconnectTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!_connected && !_connecting && !_forceClosed) await connect();
    });
  }

  void _stopReconnectLoop() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> close(bool forceClose) async {
    _forceClosed = forceClose;
    if (forceClose) _stopReconnectLoop();
    _pingTimer?.cancel();
    authReady = false;
    _transportReady = false;

    // Vor dem await zurücksetzen: der Reconnect kann schneller sein als das Schließen
    final socket = _socket;
    _socket    = null;
    _connected = false;
    _connecting = false;
    handshake.reset();

    webSocketBus.emit("DIS-AUTHENTICATE", {});
    _startReconnectLoop();
    await socket?.close();
  }

  /// Token abgelaufen/ungültig: Refresh anstoßen und die abgewiesene Aktion
  /// (falls vom Server mitgeschickt) danach erneut senden.
  void refreshForAction(Map<String, dynamic>? action) {
    if (action == null) {
      webSocketBus.emit('REFRESH_TOKEN', {});
      return;
    }
    webSocketBus.emit('REFRESH_TOKEN_FOR_ACTION', {'action': action});
  }
}