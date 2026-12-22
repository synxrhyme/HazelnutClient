import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/format.dart';
import 'package:hazelnut_ui/theme.dart';

/// Eine Nachricht als Blase: eigene rechts (Akzentfläche), fremde links (Feld mit Rahmen).
/// Uhrzeit und Status stehen in der letzten Zeile, wenn Platz ist, sonst rechts darunter.
class MessageWidget extends ConsumerWidget {
  final MessageModel message;
  final bool showName;
  final String? dayLabel;

  const MessageWidget({super.key, required this.message, this.showName = true, this.dayLabel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final userId = ref.read(messageProviderProvider).userId ?? "";
    final mine = message.senderId == userId;

    final bg = mine ? theme.accent.shade500! : theme.neutral.shade500!;
    final fg = mine ? theme.onAccent! : theme.text!;
    const r = Radius.circular(16);
    const tail = Radius.circular(5);

    // Die eigene Blase ist hell im Dark Mode und dunkel im Light Mode → jeweils das Grün des anderen Modus
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (IconData icon, Color iconColor, String iconLabel) = switch (message) {
      MessageModel(pending: 1) => (Icons.schedule_rounded, fg.withAlpha(190), "wird gesendet"),
      MessageModel(status: 2)  => (Icons.done_all_rounded, dark ? const Color(0xFF3D8C1E) : const Color(0xFF6CD23A), "gelesen"),
      MessageModel(status: 1)  => (Icons.done_all_rounded, fg.withAlpha(190), "empfangen"),
      _                        => (Icons.check_rounded, fg.withAlpha(190), "gesendet"),
    };

    final meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(clockTime(message.sentTimestamp), style: TextStyle(color: fg.withAlpha(190), fontSize: 11)),
        if (mine) ...[
          const SizedBox(width: 3),
          Icon(icon, size: 13, color: iconColor, semanticLabel: iconLabel),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (dayLabel != null)
          Align(
            alignment: Alignment.center,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: theme.neutral.shade500, borderRadius: BorderRadius.circular(12)),
              child: Text(dayLabel!, style: TextStyle(color: theme.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        if (showName && !mine)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 3),
            child: Text(
              sanitizeRawInput(message.senderName, maxLength: 30, forDisplay: true),
              style: TextStyle(color: theme.muted, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: showName ? 2 : 0, bottom: 4),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 7, 10, 6),
              decoration: BoxDecoration(
                color: bg,
                border: mine ? null : Border.all(color: theme.neutral.shade300!),
                borderRadius: BorderRadius.only(
                  topLeft: r,
                  topRight: r,
                  bottomLeft: mine ? r : tail,
                  bottomRight: mine ? tail : r,
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                children: [
                  Text(
                    sanitizeRawInput(message.text, maxLength: 65535, forDisplay: true),
                    style: TextStyle(color: fg, fontSize: 15, height: 1.35),
                  ),
                  Padding(padding: const EdgeInsets.only(bottom: 1), child: meta),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
