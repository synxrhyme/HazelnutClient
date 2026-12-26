import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ungelesen = wie bei den Haken (status 0), aber ohne den Verlauf von vor dem Beitritt (Lesemarke, siehe markHistoryRead)
Iterable<MessageModel> unreadMessages(MessageProvider messages, SharedPreferences prefs, int chatId) {
  final since = prefs.getString("read_$chatId") ?? "";
  return messages
      .messagesForChat(chatId)
      .where((m) => m.senderId != messages.userId && m.status == 0 && m.sentTimestamp.compareTo(since) > 0);
}
