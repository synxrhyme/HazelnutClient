@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/device_key_service.dart';
import 'package:hazelnut_logic/device_key_windows.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/models.dart';
// ignore: depend_on_referenced_packages
import 'package:package_info_plus/package_info_plus.dart';

// Start: flutter test --dart-define=ID=test-identifier test/windows_device_key_test.dart
// Braucht Node und HazelnutServer (mit node_modules) neben dieser Arbeitskopie. Spricht nie mit dem echten Server.
const _keyName = 'hazelnut_device_key_test';
const _store = WindowsDeviceKeyStore(_keyName);

/// DeviceKeyService mit Testschlüssel, damit der echte Schlüssel dieses PCs unberührt bleibt.
class _TestDeviceKey extends DeviceKeyService {
  _TestDeviceKey() : super(_store);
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

class _Db implements DatabaseService {
  @override
  Future<List<MessageModel>?> getPendingMessages() async => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Storage implements SecureStorageService {
  final Map<String, String> tokens = {};
  @override
  Future<String> getToken(String key) async => tokens[key] ?? '';
  @override
  Future<void> saveToken(String key, String token) async => tokens[key] = token;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Prefs implements PreferencesService {
  _Prefs(this.setupComplete);
  final bool setupComplete;
  @override
  Future<bool?> getBool(String key) async => setupComplete;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

late Process _server;
late StreamIterator<String> _lines;
late Map<String, dynamic> _info;

Future<dynamic> _ask(Map<String, dynamic> request) async {
  _server.stdin.writeln(jsonEncode(request));
  await _lines.moveNext();
  return jsonDecode(_lines.current);
}

WebSocketService _service(_Storage storage, WebSocketBus bus, {required bool setupComplete}) {
  final cryptoService = _Crypto(_info['serverKey']);
  return WebSocketService(
    webSocketBus: bus, secureStorage: storage, preferences: _Prefs(setupComplete), databaseService: _Db(),
    handshake: WebSocketHandshake(cryptoService: cryptoService), cryptoService: cryptoService, deviceKey: _TestDeviceKey(),
  )..setUrl('ws://127.0.0.1:${_info['port']}');
}

/// App-Start mit abgelaufenem Token: Login, Erneuerung mit dem Geräteschlüssel, neuer Login. Liefert das letzte Ereignis.
Future<String> _loginWithExpiredToken(_Storage storage) async {
  final bus = WebSocketBus();
  final service = _service(storage, bus, setupComplete: true);
  storage.tokens['authToken'] = 'abgelaufen';
  void send(String header, Map<String, dynamic> body) => service.sendRaw(jsonEncode({'header': header, 'body': body}));
  // Wie AuthService, der ohne Firebase nicht im Test läuft
  bus.on('AUTHENTICATE').listen((_) =>
      send('auth', {'type': 'login', 'userId': storage.tokens['userId'], 'authToken': storage.tokens['authToken']}));
  bus.on('REFRESH_TOKEN').listen((_) => send('refresh_request', {'userId': storage.tokens['userId']}));
  final result = Future.any([
    bus.on('AUTHENTICATED').first.then((_) => 'angemeldet'),
    bus.on('SHOW_SNACKBAR').first.then((p) => (p as Map)['title'] as String),
  ]);
  await service.connect();
  try {
    return await result.timeout(const Duration(seconds: 15));
  } finally {
    service.close(false);
  }
}

void main() {
  setUpAll(() async {
    PackageInfo.setMockInitialValues(
        appName: 'hazelnut', packageName: 'hazelnut', version: '1.0.2', buildNumber: '1', buildSignature: '');
    _server = await Process.start('node', ['test/windows_test_server.js', '../../HazelnutServer']);
    _server.stderr.transform(utf8.decoder).listen(stdout.write);
    _lines = StreamIterator(_server.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    await _lines.moveNext();
    _info = jsonDecode(_lines.current);
  });
  setUp(_store.delete);
  tearDownAll(() async {
    await _store.delete();
    await _server.stdin.close();
  });

  test('DER: führende Nullen fallen weg, hohes Bit bekommt eine Null', () {
    Uint8List rs(List<int> r, List<int> s) => Uint8List.fromList(
        [...List.filled(32 - r.length, 0), ...r, ...List.filled(32 - s.length, 0), ...s]);
    expect(ecdsaSignatureToDer(rs([0x01], [0x7f])), [0x30, 6, 2, 1, 0x01, 2, 1, 0x7f]);
    expect(ecdsaSignatureToDer(rs([0x80], [0x00, 0xff])), [0x30, 8, 2, 2, 0, 0x80, 2, 2, 0, 0xff]);
    expect(ecdsaSignatureToDer(rs([0x00], [0x01, 0x00])), [0x30, 7, 2, 1, 0, 2, 2, 1, 0]);
    final high = List.filled(32, 0xff);
    expect(ecdsaSignatureToDer(rs(high, high)), [0x30, 70, 2, 33, 0, ...high, 2, 33, 0, ...high]);
    expect(() => ecdsaSignatureToDer(Uint8List(63)), throwsArgumentError);
    expect(() => p256PublicKeyToDer(Uint8List(65)), throwsArgumentError);
  });

  test('Server akzeptiert 3000 umgewandelte Signaturen, darunter solche mit führenden Nullen', () async {
    final raw = await _ask({'op': 'raw', 'count': 3000});
    final signatures = [for (final s in raw['signatures']) base64Decode(s)];
    expect(signatures.where((s) => s[0] == 0 || s[32] == 0), isNotEmpty);
    final key = base64Encode(p256PublicKeyToDer(base64Decode(raw['xy'])));
    final hashes = await _ask({'op': 'verify', 'items': [
      for (final s in signatures)
        {'deviceKey': key, 'deviceSignature': base64Encode(ecdsaSignatureToDer(s)), 'userId': '', 'sessionKey': raw['sessionKey']},
    ]});
    expect((hashes as List).toSet(), {base64Encode(sha256.convert(base64Decode(key)).bytes)});
  });

  test('Schlüssel bleibt gleich, ist an Nutzer und Sitzung gebunden und nach dem Löschen neu', () async {
    final service = _TestDeviceKey();
    final session = Uint8List.fromList(List.generate(32, (i) => i));
    // Gleichzeitig: es darf nur ein Schlüssel entstehen
    final proofs = await Future.wait([for (var i = 0; i < 8; i++) service.proof(session, 'u1')]);
    expect({for (final p in proofs) p['deviceKey']}, hasLength(1));

    Map<String, dynamic> item(String userId, Uint8List key) => {...proofs.first, 'userId': userId, 'sessionKey': base64Encode(key)};
    final hashes = await _ask({'op': 'verify', 'items': [
      item('u1', session), item('u2', session), item('u1', Uint8List(32)),
    ]});
    expect(hashes, [base64Encode(sha256.convert(base64Decode(proofs.first['deviceKey']!)).bytes), null, null]);

    await service.delete();
    await service.delete(); // ohne Schlüssel kein Fehler
    expect((await service.proof(session, 'u1'))['deviceKey'], isNot(proofs.first['deviceKey']));
  });

  test('Windows gibt den privaten Schlüssel nicht heraus', () async {
    await _store.sign(Uint8List(1));
    final result = await Process.run('powershell', ['-NoProfile', '-Command', '''
      foreach (\$p in 'Microsoft Platform Crypto Provider','Microsoft Software Key Storage Provider') {
        try { \$k = [Security.Cryptography.CngKey]::Open('$_keyName', [Security.Cryptography.CngProvider]::new(\$p)) } catch { continue }
        "\$p | \$(\$k.ExportPolicy) | Rechner: \$(\$k.IsMachineKey)"
        foreach (\$f in 'ECCPRIVATEBLOB','PKCS8_PRIVATEKEY') {
          try { [void]\$k.Export([Security.Cryptography.CngKeyBlobFormat]::new(\$f)); "EXPORTIERT \$f" } catch { "verweigert \$f" }
        }
      }''']);
    final lines = const LineSplitter().convert('${result.stdout}'.trim());
    printOnFailure('$lines ${result.stderr}');
    // ignore: avoid_print
    print(lines.first);
    expect(lines, hasLength(3), reason: 'genau ein Speicher hat den Schlüssel');
    expect(lines.first, endsWith('| None | Rechner: False'));
    expect(lines.skip(1), everyElement(startsWith('verweigert')));
  });

  test('Registrieren und Token erneuern am lokalen Server', () async {
    final storage = _Storage();
    final service = _service(storage, WebSocketBus(), setupComplete: false);
    final answer = Completer<Map<String, dynamic>>();
    service.onMessage = (data) {
      if (data['header'] == 'registration_response') answer.complete(data);
    };
    await service.sendRaw(jsonEncode(
        {'header': 'auth_request', 'body': {'type': 'signup', 'username': 'windowstest', 'notifications': false}}));
    await service.connect();
    final signup = await answer.future.timeout(const Duration(seconds: 15));
    service.close(false);
    expect(signup['statusCode'], 0);
    storage.tokens['userId'] = signup['body']['userId'];

    final users = await _ask({'op': 'users'}) as List;
    final key = (await _TestDeviceKey().proof(Uint8List(32), ''))['deviceKey']!;
    expect(users.single['deviceKeyHash'], base64Encode(sha256.convert(base64Decode(key)).bytes));

    expect(await _loginWithExpiredToken(storage), 'angemeldet');
    expect(storage.tokens['authToken'], isNot('abgelaufen'));

    // Anderer Schlüssel, etwa auf einem fremden PC: keine Erneuerung
    await _store.delete();
    expect(await _loginWithExpiredToken(storage), 'Anmeldung abgelehnt: Dieses Gerät passt nicht zum Konto');
  });
}
