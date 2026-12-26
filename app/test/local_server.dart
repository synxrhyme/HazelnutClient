import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';
// ignore: depend_on_referenced_packages
import 'package:package_info_plus/package_info_plus.dart';

/// Echter Server-Code mit Datenbank im Speicher (windows_test_server.js).
/// Braucht Node und HazelnutServer (mit node_modules) neben dieser Arbeitskopie. Spricht nie mit dem echten Server.
class LocalServer {
  LocalServer._(this._process, this._lines, this._info);

  final Process _process;
  final StreamIterator<String> _lines;
  final Map<String, dynamic> _info;

  static Future<LocalServer> start() async {
    PackageInfo.setMockInitialValues(
        appName: 'hazelnut', packageName: 'hazelnut', version: '1.0.2', buildNumber: '1', buildSignature: '');
    final process = await Process.start('node', ['test/windows_test_server.js', '../../HazelnutServer']);
    process.stderr.transform(utf8.decoder).listen(stdout.write);
    final lines = StreamIterator(process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    await lines.moveNext();
    return LocalServer._(process, lines, jsonDecode(lines.current));
  }

  String get url => 'ws://127.0.0.1:${_info['port']}';
  CryptoService crypto() => _Crypto(_info['serverKey']);

  Future<dynamic> ask(Map<String, dynamic> request) async {
    _process.stdin.writeln(jsonEncode(request));
    await _lines.moveNext();
    return jsonDecode(_lines.current);
  }

  Future<void> stop() => _process.stdin.close();
}

class _Crypto extends CryptoService {
  _Crypto(this.serverKey);
  final String serverKey;

  // Nur der erwartete Schlüssel ist der des Testservers, geprüft wird wie immer
  @override
  Future<bool> verifyServerSignature(Uint8List ciphertext, Uint8List signature, Uint8List publicKey, int timestamp) {
    expect(base64Encode(publicKey), serverPublicKey);
    return super.verifyServerSignature(ciphertext, signature, base64Decode(serverKey), timestamp);
  }
}

class MemoryStorage implements SecureStorageService {
  final Map<String, String> tokens = {};
  @override
  Future<String> getToken(String key) async => tokens[key] ?? '';
  @override
  Future<void> saveToken(String key, String token) async => tokens[key] = token;
  @override
  Future<void> deleteToken(String key) async => tokens.remove(key);
  @override
  Future<void> deleteAll() async => tokens.clear();
}
