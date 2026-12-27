import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';

final bool _mac = defaultTargetPlatform == TargetPlatform.macOS;

String shortcutLabel(String key) => _mac ? "⌘$key" : "Strg+$key";

/// Strg (unter macOS Cmd) ohne weitere Umschalter, AltGr zählt nicht als Strg.
bool isCommandPressed() {
  final keys = HardwareKeyboard.instance;
  return (_mac ? keys.isMetaPressed : keys.isControlPressed) && !keys.isAltPressed && !keys.isShiftPressed;
}

/// Zeile, die auf Maus und Tastatur reagiert.
class HoverRow extends StatelessWidget {
  const HoverRow({
    super.key,
    required this.child,
    required this.onTap,
    this.onMenu,
    this.selected = false,
    this.radius = 8,
    this.height,
    this.padding = const EdgeInsets.symmetric(horizontal: 10),
  });

  final Widget child;
  final VoidCallback onTap;
  final void Function(Offset position)? onMenu;
  final bool selected;
  final double radius;
  final double? height;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? Palette.of(context).chip : Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
        child: Container(height: height, padding: padding, alignment: height == null ? null : Alignment.centerLeft, child: child),
      ),
    ),
  );
}

/// Eingabefeld im Stil des Entwurfs.
InputDecoration fieldDecoration(Palette p, {String? hint, Widget? prefix, Widget? suffix, double radius = 12, Color? border}) {
  OutlineInputBorder outline(Color color) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: color));
  return InputDecoration(
    hintText: hint,
    prefixIcon: prefix,
    suffixIcon: suffix,
    prefixIconConstraints: const BoxConstraints(),
    suffixIconConstraints: const BoxConstraints(),
    isDense: true,
    filled: true,
    fillColor: p.field,
    hoverColor: Colors.transparent,
    hintStyle: TextStyle(color: p.muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    counterText: "",
    border: outline(border ?? p.strong),
    enabledBorder: outline(border ?? p.strong),
    focusedBorder: outline(p.text),
  );
}

class StatusDot extends StatelessWidget {
  const StatusDot(this.color, {super.key, this.size = 7});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

typedef MenuEntry = ({String label, String? shortcut, VoidCallback run});

Future<void> showMenuAt(BuildContext context, Offset position, List<MenuEntry> entries) async {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final p = Palette.of(context);
  final entry = await showMenu<MenuEntry>(
    context: context,
    constraints: const BoxConstraints.tightFor(width: 224),
    // gilt auch fürs Schließen, reverseDuration beachtet showMenu nicht
    popUpAnimationStyle: const AnimationStyle(duration: Duration(milliseconds: 50)),
    position: RelativeRect.fromRect(position & Size.zero, Offset.zero & overlay.size),
    items: [
      for (final e in entries)
        PopupMenuItem(
          value: e,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(child: Text(e.label, style: TextStyle(fontSize: 14, color: p.text))),
              if (e.shortcut != null) Text(e.shortcut!, style: TextStyle(fontSize: 12, color: p.muted)),
            ],
          ),
        ),
    ],
  );
  entry?.run();
}

/// Rückfrage oder Hinweis. true = bestätigt.
Future<bool> askDialog(
  BuildContext context, {
  required String title,
  required String text,
  required String confirm,
  bool danger = false,
  bool cancel = true,
}) async {
  final p = Palette.of(context);
  final result = await showDialog<bool>(
    context: context,
    barrierColor: p.scrim,
    builder: (context) => Dialog(
      child: Container(
        width: 420,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(text, style: TextStyle(color: p.muted, fontSize: 14, height: 1.4)),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (cancel)
                  TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text("Abbrechen")),
                const SizedBox(width: 8),
                ElevatedButton(
                  autofocus: !cancel,
                  style: danger ? ElevatedButton.styleFrom(backgroundColor: p.error, foregroundColor: p.dark ? p.onAccent : Colors.white) : null,
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(confirm),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return result ?? false;
}
