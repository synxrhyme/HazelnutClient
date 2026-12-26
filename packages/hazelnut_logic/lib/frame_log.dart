import 'package:flutter/foundation.dart';

class Frame {
  Frame(this.sent, this.header, this.bytes, this.body) : time = DateTime.now();

  final DateTime time;
  final bool sent;
  final String header;
  final int bytes;

  /// Entschlüsselter Inhalt, Geheimnisse schon ersetzt.
  final Object? body;

  bool get isPing => header == "ping" || header == "pong";
}

/// Verkehr mit dem Server für die Debug-Ansicht. Nur im Speicher und begrenzt.
class FrameLog extends ChangeNotifier {
  static const int maxFrames = 500;
  static const int _maxBodyBytes = 64 * 1024;

  final List<Frame> _frames = [];
  List<Frame> get frames => List.unmodifiable(_frames);

  void add({required bool sent, required Object? json, required int bytes}) {
    final header = json is Map ? "${json["header"] ?? json["type"] ?? "?"}" : "leer";
    _frames.add(Frame(sent, header, bytes, bytes > _maxBodyBytes ? "Zu groß für die Anzeige" : maskSecrets(json)));
    if (_frames.length > maxFrames) _frames.removeAt(0);
    notifyListeners();
  }

  void clear() {
    _frames.clear();
    notifyListeners();
  }
}

final _secretKey = RegExp(r"token|key|signature|auth|password|secret|cipher|^(hash|id|iv|tag)$", caseSensitive: false);

/// Kopie ohne Tokens, Schlüssel, Signaturen und Chat-Passwörter. Im Zweifel wird zu viel verdeckt.
Object? maskSecrets(Object? value) => switch (value) {
  Map() => {
    for (final MapEntry(:key, :value) in value.entries)
      "$key": value != null && key != "authStatusCode" && _secretKey.hasMatch("$key") ? "•••" : maskSecrets(value),
  },
  List() => [for (final item in value) maskSecrets(item)],
  _ => value,
};
