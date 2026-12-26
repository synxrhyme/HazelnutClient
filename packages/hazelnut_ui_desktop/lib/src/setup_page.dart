import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends ConsumerState<SetupPage> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (sanitizeRawInput(_name.text).isEmpty) return;
    final deps = ref.read(sessionProvider).deps;
    if (!deps.webSocketService.isConnected) {
      deps.webSocketBus.emit("SHOW_SNACKBAR", {"severity": "error", "title": "Keine Verbindung zum Server"});
      return;
    }
    ref.read(loadingServiceProvider).show();
    await ref.read(authServiceProvider).signUp(context, _name.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Center(
      child: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: const Text(
                "Willkommen bei Hazelnut",
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -.3),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "Such dir einen Namen aus. Andere sehen ihn in jedem Chat, dem du beitrittst.",
              style: TextStyle(color: p.muted, fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: 28),
            const Text("Username", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Semantics(
              label: "Username",
              child: TextField(
                controller: _name,
                autofocus: true,
                maxLength: 30,
                style: const TextStyle(fontSize: 15),
                decoration: fieldDecoration(p),
                onSubmitted: (_) => _submit(),
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: ref.read(sessionProvider).connection,
                    builder: (_, connection, _) {
                      // Ohne Konto gibt es keine Anmeldung: verbunden heißt hier nur, dass der Server antwortet
                      final connected = connection == Connection.connecting || connection == Connection.online;
                      return Row(
                        children: [
                          StatusDot(connected ? p.green : p.error, size: 8),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              connected
                                  ? "Mit dem Server verbunden"
                                  : connection == Connection.incompatible
                                  ? connection.label
                                  : "Keine Verbindung zum Server",
                              style: TextStyle(color: p.muted, fontSize: 13),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 16),
                ValueListenableBuilder(
                  valueListenable: _name,
                  builder: (_, value, _) => ElevatedButton(
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: value.text.trim().isEmpty ? null : _submit,
                    child: const Text("Loslegen"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
