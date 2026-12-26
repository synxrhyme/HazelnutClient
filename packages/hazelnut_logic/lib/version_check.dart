import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

const hazelnutSite = "https://hazelnut.synxrhyme.com";

/// Vergleicht Versionen der Form 1.2.3 (release.ps1 lässt keine andere zu).
bool isNewerVersion(String latest, String current) {
  final l = latest.split(".").map(int.parse).toList();
  final c = current.split(".").map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (l[i] != c[i]) return l[i] > c[i];
  }
  return false;
}

/// Die veröffentlichte Version, wenn sie neuer ist als diese App, sonst null. Wirft ohne Netz.
Future<({String latest, String current})?> findUpdate() async {
  final response = await http.get(Uri.parse("$hazelnutSite/apk/latest.json")).timeout(const Duration(seconds: 10));
  final String latest = jsonDecode(response.body)["version"];
  final String current = (await PackageInfo.fromPlatform()).version;
  return isNewerVersion(latest, current) ? (latest: latest, current: current) : null;
}
