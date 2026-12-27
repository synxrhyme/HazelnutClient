import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/frame_log.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/server_message_handler.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/src/desktop_shell.dart';

enum Connection {
  online("Verbunden"),
  connecting("Verbinde …"),
  offline("Offline"),
  incompatible("Version passt nicht zum Server");

  const Connection(this.label);
  final String label;
}

/// Verbindet Logik und Desktop-Oberfläche, von der Anmeldung bis zu den Meldungen.
class DesktopSession {
  DesktopSession(this.deps, this.shell);

  final AppDependencies deps;
  final DesktopShell shell;
  late final ProviderContainer container = ProviderContainer(overrides: [
    appDependenciesProvider.overrideWithValue(deps),
    sessionProvider.overrideWithValue(this),
  ]);

  final FrameLog frames = FrameLog();
  final ValueNotifier<Connection> connection = ValueNotifier(Connection.offline);
  final ValueNotifier<bool> registered = ValueNotifier(false);
  final ValueNotifier<String> username = ValueNotifier("");
  final ValueNotifier<int?> openChat = ValueNotifier(null);
  final ValueNotifier<bool> debugOpen = ValueNotifier(false);

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  Future<void> start(String serverUrl) async {
    container.read(authServiceProvider); // hört ab jetzt auf den Bus
    registered.value = await deps.prefsService.getBool("setupComplete") ?? false;
    await _loadAccount();

    void on(String event, void Function(dynamic) run) => _subscriptions.add(deps.webSocketBus.on(event).listen(run));
    on("REGISTERED", (_) async {
      await _loadAccount();
      registered.value = true;
    });
    on("USER_SIGNED_OUT", (_) {
      registered.value = false;
      openChat.value = null;
      debugOpen.value = false;
      frames.clear();
    });
    on("MESSAGE_RECEIVED", (message) => _notify(message as MessageModel));
    for (final event in ["AUTHENTICATED", "DIS-AUTHENTICATE", "VERSION_INCOMPATIBLE"]) {
      on(event, (_) => _updateConnection());
    }
    frames.addListener(_updateConnection);
    shell.onOpenChat = (chatId) => openChat.value = chatId;
    shell.onQuit = _quit;

    deps.webSocketService
      ..frameLog = frames
      ..onMessage = ((data) => handleServerMessage(container, data))
      ..setUrl(serverUrl);
    unawaited(deps.webSocketService.connect()); // offline hinge der Start sonst im Timeout
  }

  Future<void> _loadAccount() async {
    username.value = await deps.secureStorageService.getToken("username");
    final messages = container.read(messageProviderProvider);
    await Future.wait([
      container.read(chatProviderProvider).loadChats(),
      messages.loadAll(),
      messages.loadUserId(deps.secureStorageService),
    ]);
  }

  void _updateConnection() {
    final ws = deps.webSocketService;
    connection.value = ws.isIncompatible
        ? Connection.incompatible
        : ws.isAuthReady
        ? Connection.online
        : ws.isConnected
        ? Connection.connecting
        : Connection.offline;
  }

  Future<void> _notify(MessageModel message) async {
    // Wer die App gerade benutzt, sieht die Zahl in der Chatliste
    if (!shell.preferences.notify || message.senderId == container.read(messageProviderProvider).userId) return;
    if (await shell.isInFront()) return;

    final chat = container.read(chatProviderProvider).chats.where((c) => c.chatId == message.chatId).firstOrNull;
    final preview = shell.preferences.preview;
    shell.notify(
      chatId: message.chatId,
      title: preview && chat != null ? chat.chatName : "Hazelnut",
      body: preview
          ? "${sanitizeRawInput(message.senderName, maxLength: 30)}: ${sanitizeRawInput(message.text, maxLength: 200)}"
          : "Neue Nachricht",
    );
  }

  Future<void> _quit() async {
    unawaited(deps.webSocketService.close(true)); // die Antwort des Servers nicht abwarten
    final db = deps.databaseService; // schließt erst nach laufenden Schreibzugriffen
    await Future.wait([db.chatDb.close(), db.messageDb.close(), db.userDb.close()]);
  }

  Future<void> dispose() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await deps.webSocketService.close(true);
    container.dispose();
  }
}

final sessionProvider = Provider<DesktopSession>((ref) {
  throw UnimplementedError("sessionProvider setzt DesktopSession selbst");
});
