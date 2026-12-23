import 'dart:convert';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:flutter/services.dart';

/// Schlüssel im Android-Keystore, an den das Konto gebunden ist (Gegenstück: MainActivity.kt).
/// Der private Teil verlässt den Keystore nie; der Server kennt nur den Hash des öffentlichen.
class DeviceKeyService {
  static const _channel = MethodChannel('hazelnut/device_key');

  /// Felder für `auth_request` ([userId] leer) und `refresh_request`. Erzeugt den Schlüssel bei Bedarf.
  Future<Map<String, String>> proof(Uint8List sessionKey, String userId) async {
    final sessionHash = base64Encode((await crypto.Sha256().hash(sessionKey)).bytes);
    final result = await _channel.invokeMapMethod<String, Uint8List>(
        'sign', utf8.encode('hazelnut-device-v1|$userId|$sessionHash'));
    return {
      "deviceKey": base64Encode(result!["publicKey"]!),
      "deviceSignature": base64Encode(result["signature"]!),
    };
  }

  Future<void> delete() => _channel.invokeMethod('delete');
}
