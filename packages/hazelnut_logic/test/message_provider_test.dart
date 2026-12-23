import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_shared/models.dart';

class _Storage implements SecureStorageService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Db implements DatabaseService {
  int loads = 0;
  final List<int?> messageLoads = [];
  bool fail = false;
  List<String> ids = ["a"];

  @override
  Future<List<ChatModel>> loadAllChats() async {
    loads++;
    if (fail) throw StateError("kaputt");
    return [ChatModel(chatId: 1, chatName: "", chatAuth: "", createdById: "", createdByName: "", createdTimestamp: "")];
  }

  @override
  Future<List<MessageModel>> loadMessages({int? chatId}) async {
    messageLoads.add(chatId);
    final snapshot = [...ids];
    await Future.delayed(const Duration(milliseconds: 5));
    return [
      for (final id in snapshot)
        MessageModel(messageId: id, chatId: 1, text: "", senderId: "", senderName: "",
            sentTimestamp: "", receivedTimestamp: "", pending: 0),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test("loadAll: gleichzeitige Aufrufe teilen sich einen Folgelauf und sehen den neuesten Stand", () async {
    final db = _Db();
    final provider = MessageProvider(_Storage(), db, WebSocketBus()); // lädt selbst einmal
    await Future.delayed(const Duration(milliseconds: 1)); // erster Lauf hat "a" schon gelesen
    db.ids = ["a", "b"];
    await Future.wait([for (var i = 0; i < 10; i++) provider.loadAll()]);
    expect(provider.messagesForChat(1).map((m) => m.messageId), ["a", "b"]);
    expect(db.loads, 2);
  });

  test("loadChatsOf: lädt nur den betroffenen Chat, bei unbekannter ID alles", () async {
    final db = _Db();
    final provider = MessageProvider(_Storage(), db, WebSocketBus());
    await provider.loadAll();
    db.messageLoads.clear();

    db.ids = ["a", "b"];
    await provider.loadChatsOf({"a"});
    expect(db.messageLoads, [1]);
    expect(provider.messagesForChat(1).map((m) => m.messageId), ["a", "b"]);

    await provider.loadChatsOf({"a", "unbekannt"});
    expect(db.messageLoads, [1, null]);
  });

  test("loadAll: lädt nach einem Fehler wieder", () async {
    final db = _Db();
    final provider = MessageProvider(_Storage(), db, WebSocketBus());
    await provider.loadAll();
    db.fail = true;
    await expectLater(provider.loadAll(), throwsStateError);
    db.fail = false;
    db.ids = ["c"];
    await provider.loadAll();
    expect(provider.messagesForChat(1).single.messageId, "c");
  });
}
