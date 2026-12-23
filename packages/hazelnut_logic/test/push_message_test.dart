import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/push_message.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';

class _Storage implements SecureStorageService {
  _Storage(this.pushKey);
  final String pushKey;
  @override
  Future<String> getToken(String key) async => key == "pushKey" ? pushKey : "";
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

String _key(int byte) => base64Encode(List.filled(32, byte));

void main() {
  // Vom Server erzeugt (util/CryptUtils.js, Schlüssel = 32-mal 7)
  const data = {
    "type": "new_message",
    "iv": "sDXaLWaSrd/KXmT7",
    "data": "GWk0fDxw3D0mVO/98pCC4xqkUfZmtXYXh4/y4aCO3hFAvy3NJPjTj2lzq7ZjhW+IeEOvXWEye4ySorr9E85Kb6+AjYHnibO1x2urZ3DCVlX13nBrGq3rJl6AaA/k87Cr6bdFLvqE+ihMAykzKMCM95zwgAGkGwqCwsBlCO0yhA/4RViN4YuxhxSR7LnGt3hJ6ZbmNg==",
    "tag": "n3fZMX2bZRenEDKzf1CFJg==",
  };

  test("entschlüsselt einen Push des Servers als ungelesene Nachricht", () async {
    final push = (await PushMessage.decrypt(data, _Storage(_key(7))))!;
    expect(push.chatName, "Team");
    expect(push.truncated, isFalse);
    expect(push.message.exportJson(), {
      "messageId": "m1", "pending": 0, "chatId": 7, "senderId": "u-a", "senderName": "alice", "text": "Hallo \u{1F330}",
      "sentTimestamp": "2026-11-30T10:00:00.000Z", "receivedTimestamp": "", "status": 0,
    });
  });

  test("abgemeldet (kein Schlüssel) → null, falscher Schlüssel → Fehler", () async {
    expect(await PushMessage.decrypt(data, _Storage("")), isNull);
    await expectLater(PushMessage.decrypt(data, _Storage(_key(8))), throwsA(anything));
  });
}
