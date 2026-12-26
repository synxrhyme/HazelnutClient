import 'package:flutter/material.dart';
import 'package:hazelnut_shared/theme.dart';

const _weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"];

String _two(int n) => n.toString().padLeft(2, "0");

/// Uhrzeit einer Nachricht (lokal), z. B. "16:04". Leer bei ungültigem Zeitstempel.
String clockTime(String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  return t == null ? "" : "${_two(t.hour)}:${_two(t.minute)}";
}

/// Zeit für die Chatliste: heute Uhrzeit, gestern "Gestern", diese Woche Wochentag, sonst Datum.
String listTime(String iso, {DateTime? now}) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return "";
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days <= 0) return clockTime(iso);
  if (days == 1) return "Gestern";
  if (days < 7) return _weekdays[t.weekday - 1];
  return "${_two(t.day)}.${_two(t.month)}.";
}

/// Tagestrenner im Chat: "Heute", "Gestern" oder Datum.
String dayLabel(String iso, {DateTime? now}) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return "";
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days <= 0) return "Heute";
  if (days == 1) return "Gestern";
  return "${_two(t.day)}.${_two(t.month)}.${t.year}";
}

/// Avatar mit Anfangsbuchstaben auf gedämpfter Fläche (Farbe stabil je Name).
class LetterAvatar extends StatelessWidget {
  const LetterAvatar({super.key, required this.name, this.size = 42, this.radius});

  final String name;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<CustomColors>()!;
    final colors = c.profileColors!;
    final tint = colors[name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) % colors.length];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tint.withAlpha(0x40), borderRadius: BorderRadius.circular(radius ?? size * 0.38)),
        child: Text(
          name.isEmpty ? "?" : name.characters.first.toUpperCase(),
          style: TextStyle(color: c.text, fontSize: size * 0.42, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
