import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_shared/models.dart';

void main() {
  ChatModel chat(int id, String created) => ChatModel(
      chatId: id, chatName: "c$id", chatAuth: "", createdById: "", createdByName: "", createdTimestamp: created);

  test("gelöschte Chats erkennen, auch wenn die chatId neu vergeben wurde", () {
    final local = [chat(0, "alt"), chat(1, "t1"), chat(2, "t2")];
    final server = [
      {"chatId": 0, "createdTimestamp": "neu"},
      {"chatId": 1, "createdTimestamp": "t1"},
      {"chatId": 5, "createdTimestamp": "t5"},
    ];
    expect(DatabaseService.deletedChatIds(local, server), [0, 2]);
    expect(DatabaseService.deletedChatIds(local, []), [0, 1, 2]);
  });
}
