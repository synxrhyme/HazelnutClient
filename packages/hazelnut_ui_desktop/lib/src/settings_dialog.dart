import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/chat_actions.dart';
import 'package:hazelnut_ui_desktop/src/chat_list.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

Future<void> showSettingsDialog(BuildContext context) => showDialog(
  context: context,
  barrierColor: Palette.of(context).scrim,
  builder: (_) => const SettingsDialog(),
);

enum _Tab {
  account("Konto"),
  notifications("Benachrichtigungen"),
  window("Start und Fenster"),
  about("Über Hazelnut");

  const _Tab(this.label);
  final String label;
}

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  _Tab _tab = _Tab.account;
  bool _autostart = false;
  String _version = "";

  DesktopSession get _session => ref.read(sessionProvider);

  @override
  void initState() {
    super.initState();
    _readAutostart();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    });
  }

  // Immer vom System lesen: man kann den Autostart auch dort abschalten
  Future<void> _readAutostart() async {
    try {
      final value = await _session.shell.isAutostart();
      if (mounted) setState(() => _autostart = value);
    } catch (e) {
      debugPrint("[Desktop] Autostart nicht lesbar: $e");
    }
  }

  Future<void> _setAutostart(bool value) async {
    try {
      await _session.shell.setAutostart(value);
    } catch (e) {
      debugPrint("[Desktop] Autostart nicht geändert: $e");
    }
    await _readAutostart();
  }

  Future<void> _deleteAccount() async {
    final confirmed = await askDialog(
      context,
      title: "Konto löschen?",
      text: "Dein Konto, deine Chat-Mitgliedschaften und deine gesendeten Nachrichten werden auf dem Server gelöscht. "
          "Das lässt sich nicht rückgängig machen.",
      confirm: "Löschen",
      danger: true,
    );
    if (!confirmed || !mounted) return;
    if (await ref.read(chatActionsProvider).deleteAccount()) return;
    _session.deps.webSocketBus.emit("SHOW_SNACKBAR", {
      "severity": "error",
      "title": "Keine Verbindung zum Server. Bitte später erneut versuchen.",
    });
  }

  List<Widget> _rows(Palette p) {
    final preferences = _session.shell.preferences;
    Future<void> save(Future<void> change) async {
      await change;
      if (mounted) setState(() {});
    }

    return switch (_tab) {
      _Tab.account => [
        _Row(label: "Username", trailing: Text(_session.username.value, style: TextStyle(color: p.muted))),
        _Row(label: "Verbindung", trailing: ConnectionLabel(session: _session)),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                "Löscht dein Konto, deine Chat-Mitgliedschaften und deine gesendeten Nachrichten auf dem Server.",
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
            ),
            const SizedBox(width: 24),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: p.error,
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontFamily: "Manrope", fontSize: 14, fontWeight: FontWeight.w600),
              ),
              onPressed: _deleteAccount,
              child: const Text("Konto löschen"),
            ),
          ],
        ),
      ],
      _Tab.notifications => [
        _Row.toggle(
          label: "Bei neuen Nachrichten benachrichtigen",
          note: "Nur solange Hazelnut läuft, auch im Hintergrund.",
          value: preferences.notify,
          onChanged: (v) => save(preferences.setNotify(v)),
        ),
        _Row.toggle(
          label: "Absender und Text anzeigen",
          note: "Sonst steht dort nur „Neue Nachricht“.",
          value: preferences.preview,
          onChanged: (v) => save(preferences.setPreview(v)),
        ),
      ],
      _Tab.window => [
        _Row.toggle(
          label: "Beim Schließen weiterlaufen",
          note: "Hazelnut bleibt im Infobereich und empfängt weiter Nachrichten.",
          value: preferences.keepRunning,
          onChanged: (v) => save(preferences.setKeepRunning(v)),
        ),
        _Row.toggle(
          label: "Mit dem Computer starten",
          note: "Öffnet Hazelnut im Hintergrund.",
          value: _autostart,
          onChanged: _setAutostart,
        ),
      ],
      _Tab.about => [
        _Row(label: "App-Version", trailing: Text(_version, style: TextStyle(color: p.muted))),
        _Row.toggle(
          label: "Debug-Ansicht",
          note: "Zeigt Verbindung und Nachrichten zwischen App und Server. Auch mit ${shortcutLabel("D")}.",
          value: _session.debugOpen.value,
          onChanged: (v) => setState(() => _session.debugOpen.value = v),
        ),
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final narrow = MediaQuery.sizeOf(context).width <= 860;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 760,
        height: 520,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: narrow ? 164 : 204,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
              decoration: BoxDecoration(color: p.side, border: Border(right: BorderSide(color: p.line))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(10, 0, 10, 12),
                    child: Text("Einstellungen", style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                  for (final tab in _Tab.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: HoverRow(
                        height: 36,
                        radius: 9,
                        selected: tab == _tab,
                        onTap: () => setState(() => _tab = tab),
                        child: Text(
                          tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: tab == _tab ? FontWeight.w600 : FontWeight.w500),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(_tab.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                      IconButton(
                        tooltip: "Einstellungen schließen",
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ..._rows(p),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.trailing}) : note = null, value = null, onChanged = null;
  const _Row.toggle({required this.label, required String this.note, required bool this.value, required this.onChanged})
      : trailing = null;

  final String label;
  final String? note;
  final Widget? trailing;
  final bool? value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (note != null) ...[
                    const SizedBox(height: 2),
                    Text(note!, style: TextStyle(color: p.muted, fontSize: 13)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            trailing ??
                SizedBox(
                  width: 40,
                  height: 24,
                  child: FittedBox(child: Switch(value: value!, onChanged: onChanged)),
                ),
          ],
        ),
      ),
    );
  }
}
