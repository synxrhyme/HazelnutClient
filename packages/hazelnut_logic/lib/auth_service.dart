import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_service.dart';

class AuthService {
  String? userId;
  final WebSocketBus webSocketBus;
  final SecureStorageService secureStorageService;
  
  final PreferencesService prefsService;
  final DatabaseService databaseService;
  final WebSocketService webSocketService;

  final LoadingService loadingService;

  AuthService({
    required this.webSocketBus,
    required this.secureStorageService,
    required this.prefsService,
    required this.databaseService,
    required this.webSocketService,
    required this.loadingService,
  }) {
    _refreshForActionSub = webSocketBus.on('REFRESH_TOKEN_FOR_ACTION').listen((payload) async {
      final action = (payload as Map<String, dynamic>)['action'];
      await _refreshAndRetry(action);
    });

    _refreshSub = webSocketBus.on('REFRESH_TOKEN').listen((payload) async {
      await _refreshAndRetry(null);
    });

    _loginSub = webSocketBus.on("AUTHENTICATE").listen((payload) async {
      await signIn();
    });
  
    _loggedInSub = webSocketBus.on("AUTHENTICATED").listen((payload) async {
      _authenticated = true;
    });

    _deLoginSub = webSocketBus.on("DIS-AUTHENTICATE").listen((payload) async {
      _authenticated = false;
    });
    
    _signoutSub = webSocketBus.on("IVCRED_SIGNOUT").listen((payload) async {
      await signOut();
    });
  }

  StreamSubscription? _refreshForActionSub;
  StreamSubscription? _refreshSub;
  StreamSubscription? _loginSub;
  StreamSubscription? _loggedInSub;
  StreamSubscription? _deLoginSub;
  StreamSubscription? _signoutSub;

  bool _authenticated = false;
  set authenticated(bool value) => _authenticated = value;

  /// false = Push gewünscht, aber kein FCM-Token bekommen; nichts gesendet.
  Future<bool> signUp(BuildContext context, String username) async {
    return _sendRegistration(context, username);
  }

  Future<void> signIn() async {
    if (_authenticated) return;

    userId = await secureStorageService.getToken("userId");
    final String authToken = await secureStorageService.getToken("authToken");

    webSocketService.sendRaw(jsonEncode(
      {
        "header": "auth",
        "body": {
          "type": "login",
          "userId": userId,
          "authToken": authToken
        }
      }
    ));
  }

  Future<bool> _sendRegistration(BuildContext context, String username) async {
    final bool notifications = await prefsService.getBool("notifications") ?? false;
    final String fcmToken = notifications ? await _fetchPushToken() : "";
    if (notifications && fcmToken.isEmpty) return false;
    final safeUsername = sanitizeRawInput(username, maxLength: 30);

    Map<String, dynamic> request = {
      "header": "auth_request",
      "body": {
        "type": "signup",
        "username": safeUsername.toString(),
        "notifications": notifications,
        if (notifications) "fcmToken": fcmToken,
        if (notifications) "pushKey": await _pushKey(),
      }
    };

    webSocketService.sendRaw(jsonEncode(request));
    return true;
  }

  /// Speichert die Wahl zu Benachrichtigungen. Rückgabe: ob sie jetzt an sind (Android kann sie verweigern).
  Future<bool> setNotifications(bool wanted) async {
    final bool active = wanted && !Platform.isWindows && // FCM gibt es unter Windows nicht
        (await FirebaseMessaging.instance.requestPermission()).authorizationStatus == AuthorizationStatus.authorized;
    await prefsService.setBool("notifications", active);
    unawaited(syncPush());
    return active;
  }

  Future<void> _pushSync = Future.value();

  /// Gleicht Google-Kennung und Server mit der Wahl ab. Nacheinander, damit die letzte Wahl gewinnt.
  Future<void> syncPush() => _pushSync = _pushSync
      .then((_) => _syncPush())
      .catchError((e) => debugPrint("[Push] Abgleich fehlgeschlagen: $e"));

  Future<void> _syncPush() async {
    final bool active = await prefsService.getBool("notifications") ?? false;
    final bool setupComplete = await prefsService.getBool("setupComplete") ?? false;

    if (!active) await _deletePushIds();
    if (!setupComplete) return; // die Kennung holt erst die Registrierung

    final String fcmToken = active ? await _fetchPushToken() : "";
    if (active && fcmToken.isEmpty) return; // offline: nächster Start versucht es erneut

    final String? pushKey = active ? await _pushKey() : null;
    // Gespeichert ist, was der Server zuletzt bestätigt hat
    if (fcmToken == await secureStorageService.getToken("fcmToken")) return;
    await webSocketService.sendMessage(jsonEncode({
      "header": "set_push",
      "body": {"fcmToken": active ? fcmToken : null, "pushKey": ?pushKey},
    }));
  }

  /// Schlüssel, mit dem der Server Push-Inhalte für dieses Gerät verschlüsselt.
  Future<String> _pushKey() async {
    final String saved = await secureStorageService.getToken("pushKey");
    if (saved.isNotEmpty) return saved;

    final random = Random.secure();
    final String key = base64Encode(List.generate(32, (_) => random.nextInt(256)));
    await secureStorageService.saveToken("pushKey", key);
    await secureStorageService.deleteToken("fcmToken"); // Server kennt den Schlüssel noch nicht: neu melden
    return key;
  }

  Future<String> _fetchPushToken() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final String token = await messaging.getToken().timeout(const Duration(seconds: 5)) ?? "";
      unawaited(messaging.subscribeToTopic("HazelnutMessenger").catchError((_) {}));
      return token;
    } catch (_) {
      return "";
    }
  }

  // Ohne vorhandene Kennung fragt das bei Google nichts an. Offline holt es der nächste Start nach.
  Future<void> _deletePushIds() async {
    try {
      await FirebaseMessaging.instance.deleteToken().timeout(const Duration(seconds: 5));
      await FirebaseInstallations.instance.delete().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint("[Push] Kennung nicht gelöscht: $e");
    }
  }

  Future<void> _refreshAndRetry(Map<String, dynamic>? action) async {    
    webSocketService.authReady = false;
    if (action != null) webSocketService.sendMessage(jsonEncode(action)); // putting it in queue

    _authenticated = false;

    final String userId       = await secureStorageService.getToken("userId");

    if (userId.isEmpty) {
      webSocketBus.emit("SHOW_SNACKBAR", {
        "severity": "error",
        "title": "Konto auf diesem Gerät nicht gefunden",
      });

      signOut();
      return;
    }

    webSocketService.sendRaw(jsonEncode({
      "header": "refresh_request",
      "body": { "userId": userId },
    }));
  }

  void appendCredentials() {} // append credentials to message, used in websocket service

  Future<void> signOut({String? message}) async {
    userId = null;

    secureStorageService.deleteToken("username");
    secureStorageService.deleteToken("userId");
    secureStorageService.deleteToken("authToken");
    secureStorageService.deleteToken("fcmToken");
    secureStorageService.deleteToken("pushKey");
    webSocketService.deviceKey.delete();

    await prefsService.setBool("setupComplete", false);
    unawaited(setNotifications(false)); // die Einwilligung galt für dieses Konto

    databaseService.clearAll();
    webSocketService.close(false);
    webSocketBus.emit('USER_SIGNED_OUT', {});

    webSocketBus.emit("SHOW_SNACKBAR", {
      "severity": message == null ? "error" : "success",
      "title": message ?? "Abgemeldet. Der User ist unbekannt oder nicht mehr gültig.",
    });
  }

  void dispose() {
    _refreshForActionSub?.cancel();
    _refreshSub?.cancel();
    _loggedInSub?.cancel();
    _loginSub?.cancel();
    _deLoginSub?.cancel();
    _signoutSub?.cancel();
  }
}

final authServiceProvider = Provider<AuthService>((ref) {
  final deps = ref.watch(appDependenciesProvider);
  
  return AuthService(
    webSocketBus:         deps.webSocketBus,
    secureStorageService: deps.secureStorageService,
    prefsService:         deps.prefsService,
    databaseService:      deps.databaseService,
    webSocketService:     deps.webSocketService,
    loadingService:       deps.loadingService,
  );
});