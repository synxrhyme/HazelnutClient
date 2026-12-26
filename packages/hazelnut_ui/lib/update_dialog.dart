import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

const _site = "https://hazelnut.synxrhyme.com";

bool _shown = false;

/// Vergleicht Versionen der Form 1.2.3 (release.ps1 lässt keine andere zu).
bool isNewerVersion(String latest, String current) {
  final l = latest.split(".").map(int.parse).toList();
  final c = current.split(".").map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (l[i] != c[i]) return l[i] > c[i];
  }
  return false;
}

/// Nach jedem Login aufgerufen; der Hinweis kommt höchstens einmal pro App-Start.
Future<void> checkForUpdate(GlobalKey<NavigatorState> navigatorKey) async {
  if (_shown || !Platform.isAndroid) return; // latest.json beschreibt nur die APKs

  try {
    final response = await http.get(Uri.parse("$_site/apk/latest.json")).timeout(const Duration(seconds: 10));
    final String latest = jsonDecode(response.body)["version"];
    final String current = (await PackageInfo.fromPlatform()).version;
    if (_shown || !isNewerVersion(latest, current)) return;
    _shown = true;
    await _show(
      navigatorKey,
      title: "Update verfügbar",
      text: "Hazelnut $latest ist da, du nutzt noch $current. "
          "Die neue Version gibt es auf hazelnut.synxrhyme.com/download.",
      download: true,
    );
  } catch (e) {
    debugPrint("[Update] Abgleich fehlgeschlagen: $e"); // nächster Versuch beim nächsten Login
  }
}

/// App und Server haben verschiedene Hauptversionen, die Verbindung ist getrennt.
Future<void> showIncompatibleVersion(GlobalKey<NavigatorState> navigatorKey, String serverVersion) async {
  final String current = (await PackageInfo.fromPlatform()).version;
  final bool appOutdated = isNewerVersion(serverVersion, current);
  await _show(
    navigatorKey,
    title: appOutdated ? "Update nötig" : "Server ist veraltet",
    text: appOutdated
        ? "Deine Version $current passt nicht mehr zum Server ($serverVersion). Nachrichten kannst du erst nach dem "
          "Update wieder senden und empfangen. Die neue Version gibt es auf hazelnut.synxrhyme.com/download."
        : "Der Server läuft noch mit Version $serverVersion und passt nicht zu deiner App ($current). Nachrichten "
          "kannst du erst wieder senden und empfangen, wenn der Server aktualisiert ist. Starte die App dann neu.",
    download: appOutdated,
  );
}

Future<void> _show(
  GlobalKey<NavigatorState> navigatorKey, {
  required String title,
  required String text,
  required bool download,
}) async {
  final context = navigatorKey.currentState?.overlay?.context;
  if (context == null || !context.mounted) return;

  final theme = Theme.of(context).extension<CustomColors>()!;
  final bool? open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: theme.neutral.shade600,
      title: Text(title, style: TextStyle(color: theme.text)),
      content: Text(text, style: TextStyle(color: theme.text)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(download ? "Später" : "OK"),
        ),
        if (download)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("Herunterladen"),
          ),
      ],
    ),
  );
  if (open != true) return;

  try {
    await const MethodChannel("hazelnut/open_url").invokeMethod("open", "$_site/download");
  } on PlatformException catch (e) {
    debugPrint("[Update] Kein Browser gefunden: $e"); // die Adresse stand im Hinweis
  }
}
