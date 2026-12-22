import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_shared/models.dart';

class MessageProvider extends ChangeNotifier {
  MessageProvider(this.secureStorage, this.databaseService, this.webSocketBus) {
    loadAll();
    _signOutSub = webSocketBus.on('USER_SIGNED_OUT').listen((_) => loadAll());
  }

  final SecureStorageService secureStorage;
  final DatabaseService databaseService;
  final WebSocketBus webSocketBus;
  StreamSubscription? _signOutSub;

  final Map<int, List<MessageModel>> _messagesByChat = {};
  List<MessageModel> messagesForChat(int chatId) => _messagesByChat[chatId] ?? [];

  // Verlauf-Paginierung: false, sobald der Server für den Chat hasMore=false meldet.
  // Unbekannt = true (eine Anfrage zu viel liefert nur eine leere Seite).
  final Map<int, bool> _historyHasMore = {};
  final Map<int, String> _historyRequestedBefore = {};

  void setHistoryHasMore(int chatId, bool hasMore) => _historyHasMore[chatId] = hasMore;

  /// true, wenn für diese älteste Nachricht noch keine ältere Seite angefragt wurde.
  bool shouldFetchHistory(int chatId, String oldestMessageId) {
    if (_historyHasMore[chatId] == false) return false;
    if (_historyRequestedBefore[chatId] == oldestMessageId) return false;
    _historyRequestedBefore[chatId] = oldestMessageId;
    return true;
  }

  String? _userId;
  String? get userId => _userId;

  Future<void> loadUserId(SecureStorageService secureStorage) async {
    _userId = await secureStorage.getToken("userId");
    notifyListeners();
  }

  Future<void>? _loading;
  bool _loadAgain = false;

  /// Lädt alles neu. Aufrufe während eines Ladevorgangs teilen sich einen einzigen Folgelauf.
  Future<void> loadAll() {
    _loadAgain = true;
    return _loading ??= _loadUntilCurrent();
  }

  Future<void> _loadUntilCurrent() async {
    try {
      while (_loadAgain) {
        _loadAgain = false;
        await _loadOnce();
      }
    } finally {
      _loading = null;
    }
  }

  Future<void> _loadOnce() async {
    List<ChatModel> chats = await databaseService.loadAllChats();

    if (chats.isEmpty) {
      _messagesByChat.clear();
      return;
    }

    for (ChatModel chat in chats) {
      final loaded = await databaseService.loadMessagesForChat(chat.chatId);
      // DB liefert Einfügereihenfolge; nachgeladene ältere Seiten kämen sonst ans Ende.
      // messageId ist UUIDv7 → String-Sortierung = zeitliche Reihenfolge.
      loaded.sort((a, b) => a.messageId.compareTo(b.messageId));
      _messagesByChat[chat.chatId] = loaded;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _signOutSub?.cancel();
    super.dispose();
  }
}

final messageProviderProvider = ChangeNotifierProvider<MessageProvider>((ref) {
  final deps = ref.watch(appDependenciesProvider);
  return MessageProvider(deps.secureStorageService, deps.databaseService, deps.webSocketBus);
});