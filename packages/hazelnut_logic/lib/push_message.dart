import 'dart:convert';

import 'package:hazelnut_logic/crypto_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_shared/models.dart';

/// Nachricht aus einem Push. Google hat davon nur den Geheimtext gesehen.
class PushMessage {
  PushMessage(this.message, {required this.chatName, required this.truncated});

  final MessageModel message;
  final String chatName;

  /// Der Text ist nur eine Vorschau und darf nicht gespeichert werden; den ganzen bringt der Sync.
  final bool truncated;

  /// null = kein Schlüssel auf dem Gerät (abgemeldet). Wirft, wenn der Inhalt nicht zum Schlüssel passt.
  static Future<PushMessage?> decrypt(Map<String, dynamic> data, SecureStorageService secureStorage) async {
    final key = await secureStorage.getToken("pushKey");
    if (key.isEmpty) return null;
    final Map<String, dynamic> content = jsonDecode(await CryptoService().decryptAES(base64Decode(key), data));
    return PushMessage(
      MessageModel.fromJson({...content, "pending": 0}),
      chatName: content["chatName"],
      truncated: content["truncated"] == true,
    );
  }
}
