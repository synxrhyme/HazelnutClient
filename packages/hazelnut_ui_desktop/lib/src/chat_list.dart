import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/chat_actions.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/unread.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/format.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

class ChatList extends ConsumerWidget {
  const ChatList({
    super.key,
    required this.width,
    required this.compact,
    required this.search,
    required this.searchFocus,
    required this.onCreate,
    required this.onJoin,
    required this.onSettings,
    required this.onShowMembers,
  });

  final double width;

  /// Nur Avatare, für schmale Fenster.
  final bool compact;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onCreate;
  final VoidCallback onJoin;
  final VoidCallback onSettings;
  final void Function(int chatId) onShowMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final session = ref.read(sessionProvider);
    final messages = ref.watch(messageProviderProvider);
    MessageModel? last(ChatModel chat) => messages.messagesForChat(chat.chatId).lastOrNull;

    // Zuletzt benutzte Chats oben, leere nach ihrer Erstellung
    String activity(ChatModel chat) => last(chat)?.sentTimestamp ?? chat.createdTimestamp;
    final chats = [...ref.watch(chatProviderProvider).chats]..sort((a, b) => activity(b).compareTo(activity(a)));

    return Container(
      width: width,
      decoration: BoxDecoration(color: p.side, border: Border(right: BorderSide(color: p.line))),
      child: Column(
        children: [
          Padding(
            padding: compact ? const EdgeInsets.fromLTRB(0, 14, 0, 10) : const EdgeInsets.fromLTRB(18, 14, 12, 10),
            child: Row(
              mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
              children: [
                if (!compact)
                  Semantics(header: true, child: const Text("Chats", style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600))),
                Builder(
                  builder: (context) => IconButton(
                    tooltip: "Chat erstellen oder beitreten",
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () {
                      final box = context.findRenderObject()! as RenderBox;
                      showMenuAt(context, box.localToGlobal(Offset(compact ? 0 : box.size.width - 224, box.size.height + 4)), [
                        (label: "Chat erstellen", shortcut: shortcutLabel("N"), run: onCreate),
                        (label: "Chat beitreten", shortcut: shortcutLabel("J"), run: onJoin),
                      ]);
                    },
                  ),
                ),
              ],
            ),
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: search,
                  focusNode: searchFocus,
                  expands: true,
                  maxLines: null,
                  keyboardType: TextInputType.text,
                  inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
                  textAlignVertical: TextAlignVertical.center,
                  style: const TextStyle(fontSize: 14),
                  decoration: fieldDecoration(
                    p,
                    hint: "Suchen",
                    radius: 10,
                    border: p.line,
                    prefix: Padding(
                      padding: const EdgeInsets.only(left: 10, right: 8),
                      child: Icon(Icons.search_rounded, size: 18, color: p.muted),
                    ),
                    suffix: Padding(
                      padding: const EdgeInsets.only(left: 8, right: 10),
                      child: Text(shortcutLabel("K"), style: TextStyle(color: p.muted, fontSize: 12)),
                    ),
                  ).copyWith(contentPadding: EdgeInsets.zero),
                ),
              ),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([search, session.openChat]),
              builder: (context, _) {
                final query = search.text.trim().toLowerCase();
                final shown = [for (final c in chats) if (c.chatName.toLowerCase().contains(query)) c];
                if (shown.isEmpty && chats.isNotEmpty) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text("Kein Chat gefunden", textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, i) => _ChatRow(
                    chat: shown[i],
                    last: last(shown[i]),
                    compact: compact,
                    selected: shown[i].chatId == session.openChat.value,
                    onTap: () => session.openChat.value = shown[i].chatId,
                    onShowMembers: () => onShowMembers(shown[i].chatId),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: compact ? const EdgeInsets.symmetric(vertical: 10) : const EdgeInsets.fromLTRB(18, 10, 12, 10),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: p.line))),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!compact) Expanded(child: _Account(session: session)),
                IconButton(tooltip: "Einstellungen", icon: const Icon(Icons.tune_rounded), onPressed: onSettings),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Account extends StatelessWidget {
  const _Account({required this.session});

  final DesktopSession session;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ValueListenableBuilder(
        valueListenable: session.username,
        builder: (_, name, _) =>
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      ConnectionLabel(session: session),
    ],
  );
}

class ConnectionLabel extends StatelessWidget {
  const ConnectionLabel({super.key, required this.session});

  final DesktopSession session;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return ValueListenableBuilder(
      valueListenable: session.connection,
      builder: (_, connection, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(switch (connection) {
            Connection.online => p.green,
            Connection.connecting => p.warning,
            _ => p.error,
          }),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              connection.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatRow extends ConsumerWidget {
  const _ChatRow({
    required this.chat,
    required this.last,
    required this.compact,
    required this.selected,
    required this.onTap,
    required this.onShowMembers,
  });

  final ChatModel chat;
  final MessageModel? last;
  final bool compact;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onShowMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final messages = ref.watch(messageProviderProvider);
    final unread = unreadMessages(messages, ref.read(appDependenciesProvider).prefsService.prefs, chat.chatId).length;
    final last = this.last;
    final preview = last == null
        ? "Keine Nachrichten"
        : "${last.senderId == messages.userId ? "Du" : sanitizeRawInput(last.senderName, maxLength: 30)}: "
              "${sanitizeRawInput(last.text, maxLength: 80).replaceAll("\n", " ")}";

    final badge = unread == 0
        ? null
        : Semantics(
            label: unread == 1 ? "1 ungelesene Nachricht" : "$unread ungelesene Nachrichten",
            excludeSemantics: true,
            child: Container(
              height: 18,
              constraints: const BoxConstraints(minWidth: 18),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: p.green, borderRadius: BorderRadius.circular(9)),
              child: Text(
                unread > 99 ? "99+" : "$unread",
                style: TextStyle(color: p.bg, fontSize: 11, height: 1, fontWeight: FontWeight.w700),
              ),
            ),
          );

    final row = HoverRow(
      selected: selected,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      onTap: onTap,
      onMenu: (position) => showMenuAt(context, position, [
        (label: "Als gelesen markieren", shortcut: null, run: () => ref.read(chatActionsProvider).markRead(chat.chatId)),
        (label: "Mitglieder anzeigen", shortcut: null, run: onShowMembers),
        // Der Server kennt nur den Hash; nach reinem Sync ist das Feld leer
        if (chat.chatAuth.isNotEmpty)
          (label: "Chat-Passwort kopieren", shortcut: null, run: () => Clipboard.setData(ClipboardData(text: chat.chatAuth))),
      ]),
      child: compact
          ? Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                LetterAvatar(name: chat.chatName, size: 36, radius: 12),
                if (badge != null) Positioned(right: -6, top: -4, child: badge),
              ],
            )
          : Row(
              children: [
                LetterAvatar(name: chat.chatName, size: 40, radius: 12),
                const SizedBox(width: 12),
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
                              style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (last != null) ...[
                            const SizedBox(width: 8),
                            Text(listTime(last.sentTimestamp), style: TextStyle(color: p.muted, fontSize: 12)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.muted, fontSize: 13, height: 1.4),
                            ),
                          ),
                          if (badge != null) ...[const SizedBox(width: 8), badge],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
    return compact ? Tooltip(message: chat.chatName, child: row) : row;
  }
}
