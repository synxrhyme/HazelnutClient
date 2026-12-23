import 'dart:convert';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/websocket_handshake.dart';

final _ciphertext = utf8.encode("hazelnut-test-ciphertext");
const _timestamp = 1766437200000;

// Mit dem echten Server-Schlüssel signiert: passt serverPublicKey nicht dazu, käme keine App mehr online.
const _serverSignature = "X4TFgXuoapFEGQl5hByy3E84sj+ssG7H54YGs0I7yeok4TNG9fe2KfrmeiK26WcC35cYGAwqsixqMSP3HUtUBQ==";

void main() {
  test("serverPublicKey gehört zum Schlüssel des Servers", () async {
    expect(
      await CryptoService().verifyServerSignature(
          _ciphertext, base64Decode(_serverSignature), base64Decode(serverPublicKey), _timestamp),
      isTrue,
    );
  });

  test("Antwort mit fremdem, in sich gültigem Server-Schlüssel wird abgelehnt", () async {
    final algorithm = crypto.Ed25519();
    final attacker = await algorithm.newKeyPair();
    final signature = await algorithm.sign([..._ciphertext, ...utf8.encode("$_timestamp")], keyPair: attacker);

    final handshake = WebSocketHandshake(cryptoService: CryptoService());
    await expectLater(
      handshake.handleResponse({
        "statusCode": 0,
        "body": {
          "ciphertext": base64Encode(_ciphertext),
          "ed25519PublicKey": base64Encode((await attacker.extractPublicKey()).bytes),
          "ed25519Signature": base64Encode(signature.bytes),
          "timestamp": _timestamp,
        },
      }),
      throwsA(predicate((e) => "$e".contains("Signatur des Servers"))),
    );
    expect(handshake.getSessionKey(), isNull);
  });
}
