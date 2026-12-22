import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/components/message_widget.dart';
import 'package:hazelnut_ui/format.dart';
import 'package:hazelnut_ui/theme.dart';

class MessageList extends ConsumerStatefulWidget {
  final int chatId;
  const MessageList({super.key, required this.chatId});

  @override
  ConsumerState<MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<MessageList> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final List<MessageModel> messages = ref.watch(messageProviderProvider).messagesForChat(widget.chatId).reversed.toList();

    if (messages.isEmpty) {
      return Center(child: Text("Noch keine Nachrichten", style: TextStyle(color: theme.muted, fontSize: 15)));
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final MessageModel msg = messages[index];
        // Älteste geladene Nachricht wird sichtbar (Liste ist reversed) → ältere Seite holen
        if (index == messages.length - 1 && ref.read(messageProviderProvider).shouldFetchHistory(widget.chatId, msg.messageId)) {
          ref.read(appDependenciesProvider).webSocketService.sendMessage(jsonEncode({
            "header": "fetch_history",
            "body":   {"chatId": widget.chatId, "beforeMessageId": msg.messageId, "limit": 50},
          }));
        }
        final MessageModel? older = index + 1 < messages.length ? messages[index + 1] : null;
        final String day = dayLabel(msg.sentTimestamp);
        final bool newDay = older == null || dayLabel(older.sentTimestamp) != day;
        return MessageWidget(
          message: msg,
          showName: newDay || older.senderId != msg.senderId,
          dayLabel: newDay ? day : null,
        );
      },
    );
  }
}
