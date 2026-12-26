import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/src/chat_dialog.dart';
import 'package:hazelnut_ui_desktop/src/chat_list.dart';
import 'package:hazelnut_ui_desktop/src/chat_view.dart';
import 'package:hazelnut_ui_desktop/src/debug_view.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/members_panel.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/settings_dialog.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

/// Chatliste, offener Chat und Mitglieder nebeneinander, darunter bei Bedarf die Debug-Ansicht.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _searchFocus = FocusNode();
  final _search = TextEditingController();

  /// Nicht gesendete Texte je Chat.
  final Map<int, String> _drafts = {};

  /// null = noch nicht umgeschaltet: offen, wenn neben dem Chat Platz ist.
  bool? _membersOpen;

  DesktopSession get _session => ref.read(sessionProvider);

  @override
  void initState() {
    super.initState();
    // Statt Shortcuts-Widget: funktioniert auch, wenn gerade nichts den Fokus hat
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  bool get _narrow => MediaQuery.sizeOf(context).width <= 1080;
  bool get _showMembers => _membersOpen ?? !_narrow;

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;

    if (event.logicalKey == LogicalKeyboardKey.escape) return _closeTopmost();
    if (!isCommandPressed()) return false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyK:
        _searchFocus.requestFocus();
        _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
      case LogicalKeyboardKey.keyN:
        _openDialog(create: true);
      case LogicalKeyboardKey.keyJ:
        _openDialog(create: false);
      case LogicalKeyboardKey.keyD:
        _session.debugOpen.value = !_session.debugOpen.value;
      default:
        return false;
    }
    return true;
  }

  bool _closeTopmost() {
    if (_search.text.isNotEmpty || _searchFocus.hasFocus) {
      _search.clear();
      _searchFocus.unfocus();
    } else if (_narrow && _showMembers) {
      setState(() => _membersOpen = false);
    } else if (_session.debugOpen.value) {
      _session.debugOpen.value = false;
    } else {
      return false;
    }
    return true;
  }

  Future<void> _openDialog({required bool create}) async {
    final chatId = await showChatDialog(context, create: create);
    if (chatId == null || !mounted) return;
    _search.clear();
    _session.openChat.value = chatId;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final chats = ref.watch(chatProviderProvider).chats;

    return ValueListenableBuilder(
      valueListenable: _session.openChat,
      builder: (context, openChat, _) {
        final ChatModel? chat = chats.where((c) => c.chatId == openChat).firstOrNull;
        final members = chat == null || !_showMembers ? null : MembersPanel(key: ValueKey(chat.chatId), chat: chat);

        return Row(
          children: [
            ChatList(
              width: width <= 640 ? 72 : width <= 860 ? 248 : 300,
              compact: width <= 640,
              search: _search,
              searchFocus: _searchFocus,
              onCreate: () => _openDialog(create: true),
              onJoin: () => _openDialog(create: false),
              onSettings: () => showSettingsDialog(context),
              onShowMembers: (chatId) {
                _session.openChat.value = chatId;
                setState(() => _membersOpen = true);
              },
            ),
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: chat == null
                                  ? _Placeholder(
                                      hasChats: chats.isNotEmpty,
                                      onCreate: () => _openDialog(create: true),
                                      onJoin: () => _openDialog(create: false),
                                    )
                                  : ChatView(
                                      key: ValueKey(chat.chatId),
                                      chat: chat,
                                      drafts: _drafts,
                                      membersOpen: _showMembers,
                                      onToggleMembers: () => setState(() => _membersOpen = !_showMembers),
                                    ),
                            ),
                            if (members != null && !_narrow) members,
                          ],
                        ),
                        if (members != null && _narrow)
                          Positioned(
                            right: 0,
                            top: 0,
                            bottom: 0,
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 40, offset: Offset(-16, 0))],
                              ),
                              child: members,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder(
                    valueListenable: _session.debugOpen,
                    builder: (_, open, _) => open
                        ? Container(
                            height: 272,
                            decoration: BoxDecoration(color: p.card, border: Border(top: BorderSide(color: p.line))),
                            child: DebugView(compact: width <= 640),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.hasChats, required this.onCreate, required this.onJoin});

  final bool hasChats;
  final VoidCallback onCreate;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    if (hasChats) {
      return Center(child: Text("Wähle links einen Chat aus.", style: TextStyle(color: p.muted)));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("Noch keine Chats", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text("Tritt einem Chat bei oder erstelle einen neuen.", style: TextStyle(color: p.muted)),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton(onPressed: onJoin, child: const Text("Chat beitreten")),
              TextButton(onPressed: onCreate, child: const Text("Chat erstellen")),
            ],
          ),
        ],
      ),
    );
  }
}
