import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/components/notification_icon.dart';
import 'package:hazelnut_ui/components/join_chat_modal_sheet.dart';
import 'package:hazelnut_ui/format.dart';
import 'package:hazelnut_ui/pages/chat_screen.dart';
import 'package:hazelnut_ui/theme.dart';

/// Öffnet das Sheet zum Beitreten eines Chats.
void showJoinChatSheet(BuildContext context) {
  showModalBottomSheet(
    isDismissible: true,
    isScrollControlled: true,
    context: context,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: JoinChatModal(),
    ),
  );
}

class ChatListOrPlaceholder extends ConsumerStatefulWidget {
  const ChatListOrPlaceholder({super.key});

  @override
  ConsumerState<ChatListOrPlaceholder> createState() => _ChatListOrPlaceholderState();
}

class _ChatListOrPlaceholderState extends ConsumerState<ChatListOrPlaceholder> {
  String query = "";

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final String userId = ref.read(authServiceProvider).userId ?? "";
    final List<ChatModel> allChats = ref.watch(chatProviderProvider).chats;
    final messages = ref.watch(messageProviderProvider);
    final q = query.trim().toLowerCase();
    final chats = q.isEmpty ? allChats : allChats.where((c) => c.chatName.toLowerCase().contains(q)).toList();

    if (allChats.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline_rounded, size: 32, color: theme.muted),
              const SizedBox(height: 14),
              Text("Noch keine Chats", style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                "Tritt einem Chat bei oder erstelle einen neuen.",
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 14),
              ),
              const SizedBox(height: 18),
              ElevatedButton(onPressed: () => showJoinChatSheet(context), child: const Text("Chat beitreten")),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: SizedBox(
            height: 44,
            child: TextField(
              onChanged: (v) => setState(() => query = v),
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(color: theme.text, fontSize: 15),
              decoration: InputDecoration(
                hintText: "Suchen",
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: theme.muted),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
        Expanded(
          child: chats.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 32),
                  child: Text("Kein Chat gefunden", style: TextStyle(color: theme.muted, fontSize: 14)),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: chats.length,
                  itemBuilder: (context, index) {
                    final chat = chats[index];
                    final list = messages.messagesForChat(chat.chatId);
                    final MessageModel? last = list.isEmpty ? null : list.last;
                    final preview = last == null
                        ? "Keine Nachrichten"
                        : "${last.senderId == userId ? "Du" : sanitizeRawInput(last.senderName, maxLength: 30, forDisplay: true)}: ${sanitizeRawInput(last.text, maxLength: 80, forDisplay: true)}";

                    return InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(chatId: chat.chatId),
                          settings: RouteSettings(name: "chatId_${chat.chatId}"),
                        ),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 60),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Row(
                            children: [
                              LetterAvatar(name: chat.chatName),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            chat.chatName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: theme.text, fontSize: 16, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        if (last != null)
                                          Text(listTime(last.sentTimestamp), style: TextStyle(color: theme.muted, fontSize: 12)),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            preview,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: theme.muted, fontSize: 14),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        NotificationsReceivedIcon(chatId: chat.chatId),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
