import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/models.dart';

/// Was man in einem Chat tun kann, unabhängig von der Oberfläche.
class ChatActions {
  ChatActions(this._ref);

  final Ref _ref;

  AppDependencies get _deps => _ref.read(appDependenciesProvider);
  MessageProvider get _messages => _ref.read(messageProviderProvider);

  /// Speichert die Nachricht und verschickt sie, offline beim nächsten Verbinden. false = nicht angenommen.
  Future<bool> sendText(int chatId, String input) async {
    final text = input.trim();
    if (text.isEmpty) return false;

    final safeMessage = sanitizeRawInput(text, maxLength: 65536);
    // Server nimmt nur 10-KB-Frames: verschlüsselt + base64 (4/3) + Token/Metadaten passen damit sicher rein
    if (utf8.encode(jsonEncode(safeMessage)).length > 6000) {
      _deps.webSocketBus.emit("SHOW_SNACKBAR", {"severity": "error", "title": "Nachricht ist zu lang"});
      return false;
    }

    final timestamp = DateTime.now().toUtc();
    final messageData = {
      "messageId":     generateUniqueMessageId(timestamp),
      "pending":       1,
      "chatId":        chatId,
      "text":          safeMessage,
      "senderId":      await _deps.secureStorageService.getToken("userId"),
      "senderName":    await _deps.secureStorageService.getToken("username"),
      "sentTimestamp": timestamp.toIso8601String(),
    };

    try {
      await _deps.databaseService.insertMessageIntoDb(MessageModel.fromJson(messageData));
    } catch (error) {
      debugPrint("Error saving message: $error");
      if (!error.toString().contains("UNIQUE constraint failed")) return false;
      messageData["messageId"] = generateUniqueMessageId(timestamp); // ID schon vergeben
      await _deps.databaseService.insertMessageIntoDb(MessageModel.fromJson(messageData));
    }
    _messages.loadChat(chatId);
    _deps.webSocketService.sendMessage(jsonEncode({"header": "new_message", "body": messageData}));
    return true;
  }

  /// Meldet den Absendern, dass die Nachrichten dieses Chats gelesen sind. Nur aufrufen, wenn man sie wirklich sieht.
  Future<void> markRead(int chatId) async {
    final changed = await _deps.databaseService.markChatRead(chatId, await _deps.secureStorageService.getToken("userId"));
    if (changed > 0) _messages.loadChat(chatId); // Badge
    await _deps.webSocketService.sendReadReceipts();
  }

  /// Holt die Seite vor der ältesten geladenen Nachricht, höchstens einmal je Seite.
  void fetchHistory(int chatId, String oldestMessageId) {
    if (!_messages.shouldFetchHistory(chatId, oldestMessageId)) return;
    _deps.webSocketService.sendMessage(jsonEncode({
      "header": "fetch_history",
      "body":   {"chatId": chatId, "beforeMessageId": oldestMessageId, "limit": 50},
    }));
  }

  Future<void> createChat(String name, String password) => _request("create_chat", name, password);
  Future<void> joinChat(String name, String password) => _request("join_chat", name, password);

  Future<void> _request(String header, String name, String password) {
    _ref.read(loadingServiceProvider).show();
    return _deps.webSocketService.sendMessage(jsonEncode({
      "header": header,
      "body": {"chatName": name, "chatAuth": password, "timestamp": DateTime.now().toUtc().toIso8601String()},
    }));
  }

  /// false = keine Verbindung. Dann nichts in die Queue legen: die Löschung soll nicht später überraschend passieren.
  Future<bool> deleteAccount() async {
    if (!_deps.webSocketService.isAuthReady) return false;
    _ref.read(loadingServiceProvider).show();
    await _deps.webSocketService.sendMessage(jsonEncode({"header": "delete_account", "body": {}}));
    return true;
  }
}

final chatActionsProvider = Provider<ChatActions>(ChatActions.new);
