import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/chat_actions.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

/// Chat erstellen oder beitreten. Liefert die chatId, sobald der Server zugestimmt hat, sonst null.
Future<int?> showChatDialog(BuildContext context, {required bool create}) => showDialog<int>(
  context: context,
  barrierColor: Palette.of(context).scrim,
  builder: (_) => _ChatDialog(create: create),
);

class _ChatDialog extends ConsumerStatefulWidget {
  const _ChatDialog({required this.create});

  final bool create;

  @override
  ConsumerState<_ChatDialog> createState() => _ChatDialogState();
}

class _ChatDialogState extends ConsumerState<_ChatDialog> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  late final StreamSubscription<dynamic> _done;

  @override
  void initState() {
    super.initState();
    _done = ref
        .read(appDependenciesProvider)
        .webSocketBus
        .on(widget.create ? "CHAT_CREATED" : "CHAT_JOINED")
        .listen((chatId) {
          if (mounted) Navigator.of(context).pop(chatId as int);
        });
  }

  @override
  void dispose() {
    _done.cancel();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && _password.text.isNotEmpty;

  void _submit() {
    if (!_valid) return;
    final deps = ref.read(appDependenciesProvider);
    if (!deps.webSocketService.isAuthReady) {
      deps.webSocketBus.emit("SHOW_SNACKBAR", {"severity": "error", "title": "Keine Verbindung zum Server"});
      return;
    }
    final actions = ref.read(chatActionsProvider);
    widget.create ? actions.createChat(_name.text.trim(), _password.text) : actions.joinChat(_name.text.trim(), _password.text);
  }

  Widget _field(Palette p, String label, TextEditingController controller, {bool secret = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Semantics(
        label: label,
        child: TextField(
          controller: controller,
          autofocus: !secret,
          obscureText: secret,
          style: const TextStyle(fontSize: 14),
          decoration: fieldDecoration(p),
          onSubmitted: (_) => _submit(),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final title = widget.create ? "Chat erstellen" : "Chat beitreten";
    return Dialog(
      child: Container(
        width: 420,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              widget.create ? "Wer Name und Passwort kennt, kann beitreten." : "Name und Passwort bekommst du von einem Mitglied.",
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
            const SizedBox(height: 20),
            _field(p, "Chatname", _name),
            const SizedBox(height: 20),
            _field(p, "Passwort", _password, secret: true),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text("Abbrechen")),
                const SizedBox(width: 8),
                ListenableBuilder(
                  listenable: Listenable.merge([_name, _password]),
                  builder: (_, _) => ElevatedButton(onPressed: _valid ? _submit : null, child: Text(title)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
