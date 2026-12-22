import 'package:flutter/material.dart';
import 'package:hazelnut_ui/theme.dart';

class DatabaseKeyErrorPage extends StatelessWidget {
  final VoidCallback onRetry;
  final Future<void> Function() onReset;

  const DatabaseKeyErrorPage({super.key, required this.onRetry, required this.onReset});

  Future<void> _confirmReset(BuildContext context) async {
    final theme = Theme.of(context).extension<CustomColors>()!;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.neutral.shade600,
        title: Text("Lokale Daten zurücksetzen?", style: TextStyle(color: theme.text)),
        content: Text(
          "Alle Chats und Nachrichten auf diesem Gerät werden gelöscht, auch noch nicht gesendete. "
          "Eventuell musst du dich danach neu registrieren. Das lässt sich nicht rückgängig machen.",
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
            child: const Text("Zurücksetzen"),
          ),
        ],
      ),
    );
    if (confirmed == true) await onReset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 48, color: theme.error.shade500),
                const SizedBox(height: 16),
                Text(
                  "Deine Chats lassen sich nicht entschlüsseln",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.text, fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Text(
                  "Der Schlüssel für die lokalen Daten ist nicht lesbar. Versuche es erneut oder starte das Gerät neu. "
                  "Hilft das nicht, kannst du die lokalen Daten zurücksetzen.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.text),
                ),
                const SizedBox(height: 24),
                ElevatedButton(onPressed: onRetry, child: const Text("Erneut versuchen")),
                TextButton(
                  onPressed: () => _confirmReset(context),
                  style: TextButton.styleFrom(foregroundColor: theme.error.shade500),
                  child: const Text("Lokale Daten zurücksetzen"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
