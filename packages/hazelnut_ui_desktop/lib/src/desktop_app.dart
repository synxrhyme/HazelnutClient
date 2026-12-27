import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/version_check.dart';
import 'package:hazelnut_shared/theme.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/desktop_shell.dart';
import 'package:hazelnut_ui_desktop/src/home_page.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/setup_page.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> runHazelnutDesktop({
  required List<String> args,
  required Future<AppDependencies> Function() createDependencies,
  required String serverUrl,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final shell = DesktopShell(DesktopPreferences(await SharedPreferences.getInstance()));

  runApp(DesktopApp(start: () async {
    final session = DesktopSession(await createDependencies(), shell);
    await session.start(serverUrl);
    return session;
  }));
  await shell.init(hidden: args.contains(hiddenArgument));
}

class DesktopApp extends StatefulWidget {
  const DesktopApp({super.key, required this.start, this.themeMode = ThemeMode.system});

  final Future<DesktopSession> Function() start;
  final ThemeMode themeMode;

  @override
  State<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends State<DesktopApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  DesktopSession? _session;
  Object? _error;
  bool _updateShown = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      final session = await widget.start();
      if (!mounted) return;
      final bus = session.deps.webSocketBus;
      _subscriptions.addAll([
        bus.on("USER_SIGNED_OUT").listen((_) => _navigator.currentState?.popUntil((route) => route.isFirst)),
        bus.on("AUTHENTICATED").listen((_) => _checkForUpdate()),
        bus.on("VERSION_INCOMPATIBLE").listen((version) => _showIncompatible(version as String)),
      ]);
      setState(() => _session = session);
    } catch (e, stack) {
      debugPrint("[Desktop] Start fehlgeschlagen: $e\n$stack");
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _resetLocalData() async {
    await DatabaseService.resetLocalData(
      secureStorage: SecureStorageService(),
      preferences: await PreferencesService.create(),
    );
    await _start();
  }

  Future<void> _checkForUpdate() async {
    if (_updateShown || !Platform.isWindows) return; // für Linux und macOS gibt es keine Releases
    try {
      final update = await findUpdate(folder: "windows");
      if (update == null || _updateShown) return;
      _updateShown = true;
      await _info(
        "Update verfügbar",
        "Hazelnut ${update.latest} ist da, du nutzt noch ${update.current}. "
            "Die neue Version gibt es auf hazelnut.synxrhyme.com/download.",
        download: true,
      );
    } catch (e) {
      debugPrint("[Update] Abgleich fehlgeschlagen: $e"); // nächster Versuch beim nächsten Login
    }
  }

  Future<void> _showIncompatible(String serverVersion) async {
    final current = (await PackageInfo.fromPlatform()).version;
    final appOutdated = isNewerVersion(serverVersion, current);
    await _info(
      appOutdated ? "Update nötig" : "Server ist veraltet",
      appOutdated
          ? "Deine Version $current passt nicht mehr zum Server ($serverVersion). "
                "Nachrichten kannst du erst nach dem Update wieder senden und empfangen."
          : "Der Server läuft noch mit Version $serverVersion und passt nicht zu deiner App ($current). "
                "Nachrichten kannst du erst wieder senden und empfangen, wenn der Server aktualisiert ist. "
                "Starte die App dann neu.",
      download: appOutdated && Platform.isWindows,
    );
  }

  Future<void> _info(String title, String text, {bool download = false}) async {
    final context = _navigator.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    final confirmed =
        await askDialog(context, title: title, text: text, confirm: download ? "Herunterladen" : "OK", cancel: download);
    if (!download || !confirmed) return;
    try {
      await const MethodChannel("hazelnut/open_url").invokeMethod("open", "$hazelnutSite/download?platform=windows");
    } catch (e) {
      debugPrint("[Update] Kein Browser gefunden: $e"); // die Adresse stand im Hinweis
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final app = MaterialApp(
      // Erst mit der Sitzung: sonst nähme der Schlüssel den Navigator samt Ladeanzeige mit
      navigatorKey: session == null ? null : _navigator,
      debugShowCheckedModeBanner: false,
      title: "Hazelnut",
      theme: desktopTheme(lightMode),
      darkTheme: desktopTheme(darkMode),
      themeMode: widget.themeMode,
      home: Scaffold(
        body: session != null
            ? ValueListenableBuilder(
                valueListenable: session.registered,
                builder: (_, registered, _) => registered ? const HomePage() : const SetupPage(),
              )
            : _error == null
            ? const Center(child: CircularProgressIndicator())
            : _StartError(error: _error!, onRetry: _start, onReset: _resetLocalData),
      ),
      // Über dem Navigator, damit Hinweise auch bei offenem Dialog zu sehen sind
      builder: (context, child) => session == null ? child! : _Overlays(session: session, child: child!),
    );
    if (session == null) return app;
    return UncontrolledProviderScope(container: session.container, child: app);
  }
}

/// Ladeanzeige und kurze Hinweise (SHOW_SNACKBAR).
class _Overlays extends ConsumerStatefulWidget {
  const _Overlays({required this.session, required this.child});

  final DesktopSession session;
  final Widget child;

  @override
  ConsumerState<_Overlays> createState() => _OverlaysState();
}

class _OverlaysState extends ConsumerState<_Overlays> {
  late final StreamSubscription<dynamic> _subscription;
  Timer? _timer;
  Map<String, dynamic>? _notice;

  @override
  void initState() {
    super.initState();
    _subscription = widget.session.deps.webSocketBus.on("SHOW_SNACKBAR").listen((payload) {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 5), () => setState(() => _notice = null));
      setState(() => _notice = payload as Map<String, dynamic>);
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final loading = ref.watch(loadingServiceProvider).isLoading;
    final notice = _notice;
    final (IconData icon, Color color) = switch (notice?["severity"]) {
      "error" => (Icons.error_outline_rounded, p.error),
      "warning" => (Icons.error_outline_rounded, p.warning),
      "success" => (Icons.check_circle_outline_rounded, p.green),
      _ => (Icons.info_outline_rounded, p.muted),
    };

    return Stack(
      children: [
        widget.child,
        if (loading) ...[
          ModalBarrier(dismissible: false, color: p.scrim),
          const Center(child: CircularProgressIndicator()),
        ],
        if (notice != null)
          Positioned(
            left: 24,
            right: 24,
            bottom: 88,
            child: Center(
              child: Semantics(
                liveRegion: true,
                child: Material(
                  color: p.card,
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: p.line),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 20, color: color),
                        const SizedBox(width: 10),
                        Flexible(child: Text("${notice["title"]}".replaceAll("\n", " "), style: TextStyle(color: p.text, fontSize: 14))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StartError extends StatelessWidget {
  const _StartError({required this.error, required this.onRetry, required this.onReset});

  final Object error;
  final VoidCallback onRetry;
  final Future<void> Function() onReset;

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await askDialog(
      context,
      title: "Lokale Daten zurücksetzen?",
      text: "Alle Chats und Nachrichten auf diesem Gerät werden gelöscht, auch noch nicht gesendete. "
          "Eventuell musst du dich danach neu registrieren. Das lässt sich nicht rückgängig machen.",
      confirm: "Zurücksetzen",
      danger: true,
    );
    if (confirmed) await onReset();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final keyLost = error is DatabaseKeyException;
    return Center(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              keyLost ? "Deine Chats lassen sich nicht entschlüsseln" : "Hazelnut konnte nicht starten",
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SelectableText(
              keyLost
                  ? "Der Schlüssel für die lokalen Daten ist nicht lesbar. Versuche es erneut oder starte den Computer neu. "
                        "Hilft das nicht, kannst du die lokalen Daten zurücksetzen."
                  : "$error",
              style: TextStyle(color: p.muted, height: 1.4),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                ElevatedButton(onPressed: onRetry, child: const Text("Erneut versuchen")),
                const SizedBox(width: 8),
                if (keyLost)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: p.error),
                    onPressed: () => _confirmReset(context),
                    child: const Text("Lokale Daten zurücksetzen"),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
