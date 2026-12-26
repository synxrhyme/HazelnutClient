import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_shared/format.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';

/// Die anderen Mitglieder eines Chats. loadChats() meldet auch neue Mitglieder.
final membersProvider = FutureProvider.autoDispose.family<List<UserModel>, int>((ref, chatId) {
  ref.watch(chatProviderProvider);
  return ref.watch(appDependenciesProvider).databaseService.getUsersForChat(chatId);
});

class MembersPanel extends ConsumerStatefulWidget {
  const MembersPanel({super.key, required this.chat});

  final ChatModel chat;

  @override
  ConsumerState<MembersPanel> createState() => _MembersPanelState();
}

class _MembersPanelState extends ConsumerState<MembersPanel> {
  bool _showPassword = false;

  Widget _member(String name, {bool self = false}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: Row(
      children: [
        LetterAvatar(name: name, size: 32, radius: 10),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            self ? "$name (du)" : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final members = ref.watch(membersProvider(widget.chat.chatId)).value ?? const [];
    final password = widget.chat.chatAuth;
    const heading = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);

    // Ohne Online-Anzeige: der Server meldet sie nicht
    return Container(
      width: 248,
      decoration: BoxDecoration(color: p.side, border: Border(left: BorderSide(color: p.line))),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(8, 0, 8, 8), child: Text("Mitglieder", style: heading)),
          _member(ref.read(sessionProvider).username.value, self: true),
          for (final user in members) _member(user.username),
          const SizedBox(height: 20),
          Divider(color: p.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Chat-Passwort", style: heading),
                const SizedBox(height: 8),
                if (password.isEmpty)
                  // Der Server kennt nur den Hash
                  Text("Auf diesem Gerät nicht gespeichert.", style: TextStyle(color: p.muted, fontSize: 13))
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: _showPassword
                            ? SelectableText(password, style: monoFont.copyWith(fontSize: 13))
                            : Text("••••••••••", semanticsLabel: "Verborgen", style: monoFont.copyWith(fontSize: 13)),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: heading.copyWith(fontFamily: "Manrope"),
                        ),
                        onPressed: () => setState(() => _showPassword = !_showPassword),
                        child: Text(_showPassword ? "Verbergen" : "Anzeigen"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text("Damit können andere diesem Chat beitreten.", style: TextStyle(color: p.muted, fontSize: 12)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
