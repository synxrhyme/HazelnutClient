import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:hazelnut_logic/app_dependencies.dart";
import "package:hazelnut_logic/auth_service.dart";
import "package:hazelnut_ui/theme.dart";

class SetupPage1 extends ConsumerStatefulWidget {
  final void Function(bool value) callback;
  const SetupPage1({ super.key, required this.callback });

  @override
  ConsumerState<SetupPage1> createState() => _SetupPage1State();
}

class _SetupPage1State extends ConsumerState<SetupPage1> {
  bool active = false;

  @override
  void initState() {
    super.initState();
    
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final value = await ref.read(appDependenciesProvider).prefsService.getBool("notifications");
      if (mounted) {
        setState(() => active = value ?? false);
      }
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _choose(bool wanted) async {
    final bool result = await ref.read(authServiceProvider).setNotifications(wanted);
    if (!mounted) return;
    setState(() => active = result);
    widget.callback(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              "Benachrichtigungen erhalten?",
              style: TextStyle(
                color: theme.text!,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 10),
            Text(
              "Hazelnut informiert dich über neue Nachrichten, auch wenn die App geschlossen ist. Dafür erhält Google eine Kennung deines Geräts. Du kannst das in den Einstellungen jederzeit ändern.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.text!.withAlpha(150),
                fontFamily: "Manrope",
                fontSize: 15
              ),
            ),
            SizedBox(height: 40),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton(
                  onPressed: () => _choose(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: active == true
                        ? theme.accent.shade500
                        : theme.neutral.shade400,
                    foregroundColor: active == true
                        ? theme.onAccent
                        : theme.text!.withAlpha(160),
                  ),
                  child: Text("Ja"),
                ),
                ElevatedButton(
                  onPressed: () => _choose(false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: active == false
                        ? theme.accent.shade500
                        : theme.neutral.shade400,
                    foregroundColor: active == false
                        ? theme.onAccent
                        : theme.text!.withAlpha(160),
                  ),
                  child: Text("Nein"),
                )
              ],
            )
          ],
        ),
      ),
    );
  }
}