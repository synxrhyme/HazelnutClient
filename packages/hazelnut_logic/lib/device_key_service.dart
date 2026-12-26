import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:hazelnut_logic/device_key_windows.dart';

/// Öffentlicher Schlüssel als SPKI-DER, Signatur als DER.
typedef DeviceSignature = ({Uint8List publicKey, Uint8List signature});

/// Schlüsselspeicher des Systems. Weitere Plattformen (Linux, macOS) bekommen eine eigene Umsetzung.
abstract interface class DeviceKeyStore {
  factory DeviceKeyStore() => Platform.isWindows ? const WindowsDeviceKeyStore() : const _ChannelDeviceKeyStore();

  /// Unterschreibt [message] mit ECDSA-SHA256 (P-256). Erzeugt den Schlüssel bei Bedarf.
  Future<DeviceSignature> sign(Uint8List message);
  Future<void> delete();
}

/// Android-Keystore (Gegenstück: MainActivity.kt).
class _ChannelDeviceKeyStore implements DeviceKeyStore {
  const _ChannelDeviceKeyStore();

  static const _channel = MethodChannel('hazelnut/device_key');

  @override
  Future<DeviceSignature> sign(Uint8List message) async {
    final result = await _channel.invokeMapMethod<String, Uint8List>('sign', message);
    return (publicKey: result!["publicKey"]!, signature: result["signature"]!);
  }

  @override
  Future<void> delete() => _channel.invokeMethod('delete');
}

/// Schlüssel im Speicher des Systems, an den das Konto gebunden ist.
/// Der private Teil verlässt ihn nie; der Server kennt nur den Hash des öffentlichen.
class DeviceKeyService {
  DeviceKeyService([DeviceKeyStore? store]) : _store = store ?? DeviceKeyStore();

  final DeviceKeyStore _store;

  /// Felder für `auth_request` ([userId] leer) und `refresh_request`. Erzeugt den Schlüssel bei Bedarf.
  Future<Map<String, String>> proof(Uint8List sessionKey, String userId) async {
    final sessionHash = base64Encode((await crypto.Sha256().hash(sessionKey)).bytes);
    final result = await _store.sign(utf8.encode('hazelnut-device-v1|$userId|$sessionHash'));
    return {
      "deviceKey": base64Encode(result.publicKey),
      "deviceSignature": base64Encode(result.signature),
    };
  }

  Future<void> delete() => _store.delete();
}
