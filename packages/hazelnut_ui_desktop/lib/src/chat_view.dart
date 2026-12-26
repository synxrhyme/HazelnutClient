import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/chat_actions.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/format.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/src/members_panel.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

const double _maxContentWidth = 860;

class ChatView extends ConsumerStatefulWidget {
  const ChatView({
    super.key,
    required this.chat,
    required this.drafts,
    required this.membersOpen,
    required this.onToggleMembers,
  });

  final ChatModel chat;
  final Map<int, String> drafts;
  final bool membersOpen;
  final VoidCallback onToggleMembers;

  @override
  ConsumerState<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends ConsumerState<ChatView> with WidgetsBindingObserver {
  late final _text = TextEditingController(text: widget.drafts[widget.chat.chatId]);
  late final _focus = FocusNode(onKeyEvent: _onKey);
  final _scroll = ScrollController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _text.addListener(() => widget.drafts[widget.chat.chatId] = _text.text);
    Future.microtask(_markRead);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _markRead();

  // Nur melden, was man wirklich sieht: das Fenster muss im Vordergrund sein
  void _markRead() {
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    ref.read(chatActionsProvider).markRead(widget.chat.chatId);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final enter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (_text.value.composing.isValid) return KeyEventResult.ignored; // Enter bestätigt gerade eine IME-Eingabe
    if (event is KeyDownEvent) _send();
    return KeyEventResult.handled;
  }

  Future<void> _send() async {
    if (_sending) return;
    _sending = true;
    final input = _text.text;
    try {
      final accepted = await ref.read(chatActionsProvider).sendText(widget.chat.chatId, input);
      if (!accepted || !mounted) return;
      if (_text.text == input) _text.clear(); // währenddessen Getipptes bleibt stehen
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } finally {
      _sending = false;
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    ref.listen(messageProviderProvider, (_, _) => _markRead());
    final members = ref.watch(membersProvider(widget.chat.chatId)).value;

    return Column(
      children: [
        Container(
          height: 60,
          padding: const EdgeInsets.only(left: 24, right: 14),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        widget.chat.chatName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      // chat_users enthält nur die anderen
                      members == null ? "" : members.isEmpty ? "Nur du" : "${members.length + 1} Mitglieder",
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: widget.membersOpen ? "Mitglieder ausblenden" : "Mitglieder anzeigen",
                isSelected: widget.membersOpen,
                color: widget.membersOpen ? p.green : p.text,
                icon: const Icon(Icons.group_outlined),
                onPressed: widget.onToggleMembers,
              ),
            ],
          ),
        ),
        Expanded(child: _Messages(chatId: widget.chat.chatId, controller: _scroll)),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: ListenableBuilder(
                listenable: Listenable.merge([_text, _focus]),
                builder: (context, _) {
                  final canSend = _text.text.trim().isNotEmpty;
                  return Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: p.field,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _focus.hasFocus ? p.text : p.line),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _text,
                            focusNode: _focus,
                            autofocus: true,
                            minLines: 1,
                            maxLines: 6,
                            keyboardType: TextInputType.multiline,
                            style: const TextStyle(fontSize: 15, height: 22 / 15),
                            decoration: InputDecoration(
                              hintText: "Nachricht schreiben",
                              hintStyle: TextStyle(color: p.muted),
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: "Senden",
                          onPressed: canSend ? _send : null,
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(38),
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                            hoverColor: p.onAccent.withAlpha(30),
                            disabledBackgroundColor: p.chip,
                            disabledForegroundColor: p.muted,
                          ),
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Messages extends ConsumerWidget {
  const _Messages({required this.chatId, required this.controller});

  final int chatId;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.watch(messageProviderProvider);
    final messages = provider.messagesForChat(chatId);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 48).clamp(0, _maxContentWidth);
        return ListView.builder(
          controller: controller,
          reverse: true,
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final i = messages.length - 1 - index;
            final message = messages[i];
            // Älteste geladene Nachricht wird sichtbar: ältere Seite holen
            if (i == 0) ref.read(chatActionsProvider).fetchHistory(chatId, message.messageId);
            final older = i == 0 ? null : messages[i - 1];
            final day = dayLabel(message.sentTimestamp);
            final newDay = older == null || dayLabel(older.sentTimestamp) != day;
            return Center(
              child: SizedBox(
                width: width.toDouble(),
                child: MessageBubble(
                  message: message,
                  mine: message.senderId == provider.userId,
                  first: newDay || older.senderId != message.senderId,
                  day: newDay ? day : null,
                  maxWidth: (width * .86).clamp(0, 560).toDouble(),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.first,
    required this.day,
    required this.maxWidth,
  });

  final MessageModel message;
  final bool mine;

  /// Erste Nachricht dieses Absenders in Folge.
  final bool first;
  final String? day;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fg = mine ? p.onAccent : p.text;
    final faded = fg.withAlpha(204);
    const round = Radius.circular(16);
    const tail = Radius.circular(5);
    final text = sanitizeRawInput(message.text, maxLength: 65535);

    final (IconData icon, Color color, String label) = switch (message) {
      MessageModel(pending: 1) => (Icons.schedule_rounded, faded, "wird gesendet"),
      MessageModel(status: 2) => (Icons.done_all_rounded, p.read, "gelesen"),
      MessageModel(status: 1) => (Icons.done_all_rounded, faded, "empfangen"),
      _ => (Icons.check_rounded, faded, "gesendet"),
    };

    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (day != null)
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(12)),
              child: Text(day!, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        SizedBox(height: day != null ? 0 : first ? 12 : 4),
        if (first && !mine)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 3),
            child: Text(
              sanitizeRawInput(message.senderName, maxLength: 30),
              style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        GestureDetector(
          onSecondaryTapUp: (d) => showMenuAt(context, d.globalPosition, [
            (label: "Text kopieren", shortcut: null, run: () => Clipboard.setData(ClipboardData(text: text))),
          ]),
          child: Container(
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.fromLTRB(12, 7, 10, 6),
            decoration: BoxDecoration(
              color: mine ? p.accent : p.field,
              border: Border.all(color: mine ? p.accent : p.line),
              borderRadius: BorderRadius.only(
                topLeft: round,
                topRight: round,
                bottomLeft: mine ? round : tail,
                bottomRight: mine ? tail : round,
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text(text, style: TextStyle(color: fg, fontSize: 15, height: 1.4)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(clockTime(message.sentTimestamp), style: TextStyle(color: faded, fontSize: 11)),
                    if (mine) ...[const SizedBox(width: 4), Icon(icon, size: 14, color: color, semanticLabel: label)],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
