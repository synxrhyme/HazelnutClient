import 'dart:async';
import 'dart:convert';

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

  /// false = kein FCM-Token, nichts gesendet (Server leitet die userId aus dem Token ab).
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
    String fcmToken = await secureStorageService.getToken("fcmToken");
    if (fcmToken.isEmpty) {
      // initFirebase hat beim Start evtl. keins bekommen (offline, GMS-Checkin) → einmal nachholen
      try {
        fcmToken = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 5)) ?? "";
      } catch (_) {}
      if (fcmToken.isEmpty) return false;
      await secureStorageService.saveToken("fcmToken", fcmToken);
    }
    final safeUsername = sanitizeRawInput(username, maxLength: 30);

    Map<String, dynamic> request = {
      "header": "auth_request",
      "body": {
        "type": "signup",
        "username": safeUsername.toString(),
        "fcmToken": fcmToken.toString(),
      }
    };

    webSocketService.sendRaw(jsonEncode(request));
    return true;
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

    // Nur Konten von vor dem Geräteschlüssel haben noch ein Refresh-Token; damit hinterlegt der Server den Schlüssel
    final String refreshToken = await secureStorageService.getToken("refreshToken");

    webSocketService.sendRaw(jsonEncode({
      "header": "refresh_request",
      "body": { "userId": userId, if (refreshToken.isNotEmpty) "token": refreshToken },
    }));
  }

  void appendCredentials() {} // append credentials to message, used in websocket service

  Future<void> signOut({String? message}) async {
    userId = null;

    secureStorageService.deleteToken("username");
    secureStorageService.deleteToken("userId");
    secureStorageService.deleteToken("authToken");
    secureStorageService.deleteToken("refreshToken");
    webSocketService.deviceKey.delete();

    await prefsService.setBool("setupComplete", false);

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