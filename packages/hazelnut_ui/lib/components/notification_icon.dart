import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ungelesen = wie bei den Haken (status 0), aber ohne den Verlauf von vor dem Beitritt (Lesemarke, siehe markHistoryRead)
Iterable<MessageModel> unreadMessages(MessageProvider messages, SharedPreferences prefs, int chatId) {
  final since = prefs.getString("read_$chatId") ?? "";
  return messages
      .messagesForChat(chatId)
      .where((m) => m.senderId != messages.userId && m.status == 0 && m.sentTimestamp.compareTo(since) > 0);
}

class NotificationsReceivedIcon extends ConsumerWidget {
  final int chatId;
  const NotificationsReceivedIcon({super.key, required this.chatId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.read(appDependenciesProvider).prefsService.prefs;
    final messages = ref.watch(messageProviderProvider);

    final unread = unreadMessages(messages, prefs, chatId).length;
    if (unread == 0) return const SizedBox.shrink();

    final c = Theme.of(context).extension<CustomColors>()!;
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        color: c.accent.shade400,
      ),
      child: Text(
        "$unread",
        style: TextStyle(color: c.neutral.shade800, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}
