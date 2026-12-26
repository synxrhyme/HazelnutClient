import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_ui/components/standard_app_bar.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:package_info_plus/package_info_plus.dart';

class MainPage3 extends ConsumerStatefulWidget {
  const MainPage3({super.key});

  @override
  ConsumerState<MainPage3> createState() => _MainPage3State();
}

class _MainPage3State extends ConsumerState<MainPage3> {
  String username = "";
  String version = "";
  bool showDebug = false;
  bool notifications = false;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    final deps = ref.read(appDependenciesProvider);
    deps.secureStorageService
        .getToken("username")
        .then((v) => mounted ? setState(() => username = v) : null);
    deps.prefsService
        .getBool("notifications")
        .then((v) => mounted ? setState(() => notifications = v ?? false) : null);
    PackageInfo.fromPlatform().then(
      (p) => mounted
          ? setState(() => version = "${p.version} (${p.buildNumber})")
          : null,
    );
    // shortcut: Verbindungsstatus wird gepollt, weil WebSocketService nicht benachrichtigt; bei Bedarf auf Bus-Events umstellen.
    _statusTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _setNotifications(bool wanted) async {
    final bool active = await ref.read(authServiceProvider).setNotifications(wanted);
    if (!mounted) return;
    setState(() => notifications = active);
    if (wanted && !active) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Bitte erlaube Benachrichtigungen für Hazelnut in den Android-Einstellungen.",
          ),
        ),
      );
    }
  }

  Future<void> _deleteAccount() async {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final ws = ref.read(appDependenciesProvider).webSocketService;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.neutral.shade600,
        title: Text("Konto löschen?", style: TextStyle(color: theme.text)),
        content: Text(
          "Dein Konto, deine Chat-Mitgliedschaften und deine gesendeten Nachrichten werden auf dem Server gelöscht. "
          "Das lässt sich nicht rückgängig machen.",
          style: TextStyle(color: theme.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Abbrechen"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: theme.error.shade500),
            child: const Text("Löschen"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Ohne Verbindung nicht in die Queue legen: die Löschung soll nicht später überraschend passieren.
    if (!ws.isAuthReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Keine Verbindung zum Server. Bitte später erneut versuchen.",
          ),
        ),
      );
      return;
    }

    ref.read(loadingServiceProvider).show();
    await ws.sendMessage(jsonEncode({"header": "delete_account", "body": {}}));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final ws = ref.read(appDependenciesProvider).webSocketService;

    final (String statusText, Color statusColor) = ws.isAuthReady
        ? ("Verbunden", theme.success.shade500!)
        : ws.isIncompatible
        ? ("Version passt nicht zum Server", theme.error.shade500!)
        : ws.isConnected
        ? ("Verbinde …", theme.warning.shade500!)
        : ("Offline", theme.error.shade500!);

    final labelStyle = TextStyle(
      color: theme.text!.withAlpha(150),
      fontSize: 13,
    );
    final valueStyle = TextStyle(
      color: theme.text,
      fontSize: 16,
      fontFamily: "Manrope",
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: StandardAppBar(
        theme: theme,
        title: "Einstellungen",
        leading: null,
      ),
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: [
          ListTile(
            leading: Icon(Icons.person_rounded, color: theme.accent.shade400),
            title: Text("Username", style: labelStyle),
            subtitle: Text(username, style: valueStyle),
          ),
          ListTile(
            leading: Icon(Icons.circle, color: statusColor, size: 14),
            title: Text("Verbindung", style: labelStyle),
            subtitle: Text(statusText, style: valueStyle),
          ),
          ListTile(
            leading: Icon(
              Icons.info_outline_rounded,
              color: theme.accent.shade400,
            ),
            title: Text("App-Version", style: labelStyle),
            subtitle: Text(version, style: valueStyle),
          ),
          SwitchListTile(
            secondary: Icon(
              Icons.notifications_rounded,
              color: theme.accent.shade400,
            ),
            title: Text(
              "Benachrichtigungen",
              style: TextStyle(color: theme.text, fontSize: 16),
            ),
            subtitle: Text("Zustellung über Google", style: labelStyle),
            value: notifications,
            onChanged: _setNotifications,
          ),
          Divider(color: theme.neutral.shade300),
          ListTile(
            leading: Icon(
              Icons.delete_forever_rounded,
              color: theme.error.shade500,
            ),
            title: Text(
              "Konto löschen",
              style: TextStyle(color: theme.error.shade500, fontSize: 16),
            ),
            onTap: _deleteAccount,
          ),
          Divider(color: theme.neutral.shade300),
          SwitchListTile(
            secondary: Icon(
              Icons.bug_report_outlined,
              color: theme.text!.withAlpha(150),
            ),
            title: Text(
              "Debug-Ansicht",
              style: TextStyle(color: theme.text, fontSize: 16),
            ),
            value: showDebug,
            onChanged: (v) => setState(() => showDebug = v),
          ),
          if (showDebug) const _DebugView(),
        ],
      ),
    );
  }
}

/// Bisherige Debug-Seite: Chats, Nachrichten und User aus der lokalen DB.
class _DebugView extends ConsumerStatefulWidget {
  const _DebugView();

  @override
  ConsumerState<_DebugView> createState() => _DebugViewState();
}

class _DebugViewState extends ConsumerState<_DebugView> {
  int showing = 0;

  late final ChatProvider chatProvider;
  late final MessageProvider messageProvider;
  late final DatabaseService databaseService;

  @override
  void initState() {
    super.initState();

    chatProvider = ref.read(chatProviderProvider);
    messageProvider = ref.read(messageProviderProvider);
    databaseService = ref.read(appDependenciesProvider).databaseService;

    Future.microtask(() async => await chatProvider.loadChats());
    Future.microtask(() async => await messageProvider.loadAll());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final style = TextStyle(color: theme.text, fontSize: 13);

    final List<Widget> rows;
    switch (showing) {
      case 0:
        rows = [
          for (final c in chatProvider.chats)
            ListTile(
              title: Text(c.chatName, style: style),
              subtitle: Text("${c.createdByName} -- ${c.chatId}", style: style),
            ),
        ];
      case 1:
        rows = [
          for (final m in messageProvider.messagesForChat(0))
            ListTile(
              title: Text(
                "${m.senderName} -- ${m.messageId} -- pending: ${m.pending.isOdd}",
                style: style,
              ),
              subtitle: Text("${m.text} -- ${m.sentTimestamp}", style: style),
            ),
        ];
      default:
        rows = [
          FutureBuilder(
            future: databaseService.loadAllUsers(),
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              return Column(
                children: [
                  for (final u in snap.data ?? [])
                    ListTile(
                      title: Text("${u.userId} -- ${u.username}", style: style),
                      subtitle: Text(
                        "online: ${u.online} -- last seen: ${u.lastSeen}",
                        style: style,
                      ),
                    ),
                ],
              );
            },
          ),
        ];
    }

    return Column(
      children: [
        TextButton(
          onPressed: () => setState(() => showing = (showing + 1) % 3),
          child: Text(["Chats", "Messages", "Users"][showing]),
        ),
        ...rows,
      ],
    );
  }
}
