import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/encrypted_database.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' hide deleteDatabase, getDatabasesPath, openDatabase;
import 'package:path/path.dart';
import 'package:hazelnut_shared/models.dart';

/// Verschlüsselte Datenbanken sind da, aber ihr Schlüssel fehlt oder ist nicht lesbar.
class DatabaseKeyException implements Exception {}

class DatabaseService {
  DatabaseService._(this.chatDb, this.messageDb, this.userDb);

  final Database chatDb;
  final Database messageDb;
  final Database userDb;

  static Future<DatabaseService> create({required SecureStorageService secureStorage}) async {
    final key = await _loadOrCreateKey(secureStorage);
    final chatDb = await _initChatDB(key);
    final messageDb = await _initMessageDB(key);
    final userDb = await _initUserDB(key);
    return DatabaseService._(chatDb, messageDb, userDb);
  }

  static Future<String> _loadOrCreateKey(SecureStorageService secureStorage) async {
    final String saved;
    try {
      saved = await secureStorage.getToken("dbKey");
    } on PlatformException catch (e) {
      debugPrint("dbKey nicht lesbar: $e");
      throw DatabaseKeyException();
    }
    if (RegExp(r"^x'[0-9a-f]{64}'$").hasMatch(saved)) return saved;
    // Nie mit falschem oder neuem Schlüssel öffnen: SQLCipher würde die vorhandenen Dateien löschen.
    if (saved.isNotEmpty || await _hasEncryptedDatabase()) throw DatabaseKeyException();

    final random = Random.secure();
    final hex = List.generate(32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    // x'...' = roher 256-Bit-Schlüssel, SQLCipher überspringt damit die langsame Passwort-Ableitung
    final key = "x'$hex'";
    await secureStorage.saveToken("dbKey", key);
    return key;
  }

  static Future<List<String>> _paths() async {
    final dir = await getDatabasesPath();
    return [for (final name in ['chat.db', 'msg.db', 'user.db']) join(dir, name)];
  }

  static Future<bool> _hasEncryptedDatabase() async {
    for (final path in await _paths()) {
      final file = File(path);
      if (await file.exists() && await file.length() > 0 && !await isPlaintext(file)) return true;
    }
    return false;
  }

  /// Nur nach [DatabaseKeyException] aufrufen, solange keine Datenbank offen ist.
  static Future<void> resetLocalData({
    required SecureStorageService secureStorage,
    required PreferencesService preferences,
  }) async {
    for (final path in await _paths()) {
      await deleteDatabase(path);
      await deleteDatabase('$path.enc');
    }
    await secureStorage.deleteToken("dbKey");

    // Das Konto bleibt, wenn nur der Datenbankschlüssel betroffen war.
    bool loginReadable;
    try {
      loginReadable = (await secureStorage.getToken("authToken")).isNotEmpty;
    } on PlatformException {
      loginReadable = false;
    }
    if (loginReadable) return;
    await secureStorage.deleteAll();
    await preferences.setBool("setupComplete", false);
  }

  @visibleForTesting
  static Future<bool> isPlaintext(File file) async {
    if (!await file.exists()) return false;
    final header = await file.openRead(0, 16).expand((bytes) => bytes).toList();
    return listEquals(header, ascii.encode('SQLite format 3\u0000'));
  }

  // Muss vor dem Öffnen mit Schlüssel laufen: SQLCipher löscht eine Datei, die nicht zum Schlüssel passt.
  static Future<void> _encryptIfPlaintext(String path, String key) async {
    if (!await isPlaintext(File(path))) return;

    final encryptedPath = '$path.enc';
    await deleteDatabase(encryptedPath); // Rest eines abgebrochenen Versuchs

    final plain = await openDatabase(path, singleInstance: false);
    final int version;
    try {
      version = await plain.getVersion();
      await plain.execute("ATTACH DATABASE ? AS encrypted KEY ?", [encryptedPath, key]);
      await plain.rawQuery("SELECT sqlcipher_export('encrypted')");
      await plain.execute("PRAGMA encrypted.user_version = $version");
      await plain.execute("DETACH DATABASE encrypted");
    } finally {
      await plain.close();
    }

    // Erst ersetzen, wenn sich die Kopie mit dem Schlüssel lesen lässt. Bis zum rename bleibt das Original unverändert.
    final encrypted = await openDatabase(encryptedPath, password: key, singleInstance: false);
    final copiedVersion = await encrypted.getVersion();
    await encrypted.close();
    if (copiedVersion != version) throw StateError('Verschlüsselte Kopie von $path ist unvollständig');
    await File(encryptedPath).rename(path);
  }

  static Future<Database> _initChatDB(String key) async {
    final path = join(await getDatabasesPath(), 'chat.db');
    await _encryptIfPlaintext(path, key);
    return openDatabase(
      path,
      password: key,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          "CREATE TABLE chats("
            "chatId INTEGER PRIMARY KEY,"
            "chatName TEXT,"
            "chatAuth TEXT,"
            "createdById TEXT,"
            "createdByName TEXT,"
            "createdTimestamp TEXT"
          ")",
        );
        await db.execute(
          "CREATE TABLE chat_users("
            "chatId INTEGER,"
            "userId TEXT,"
            "PRIMARY KEY (chatId, userId)"
          ")",
        );
      },
    );
  }

  static Future<Database> _initMessageDB(String key) async {
    final path = join(await getDatabasesPath(), 'msg.db');
    await _encryptIfPlaintext(path, key);
    return openDatabase(
      path,
      password: key,
      version: 2,
      onUpgrade: (db, oldVersion, newVersion) =>
          db.execute("ALTER TABLE messages ADD COLUMN status INTEGER NOT NULL DEFAULT 0"),
      onCreate: (db, version) {
        return db.execute(
          "CREATE TABLE messages("
            "messageId TEXT PRIMARY KEY,"
            "pending INTEGER,"
            "chatId INTEGER,"
            "senderId TEXT,"
            "senderName TEXT,"
            "text TEXT,"
            "sentTimestamp TEXT,"
            "receivedTimestamp TEXT,"
            "status INTEGER NOT NULL DEFAULT 0"
          ")",
        );
      },
    );
  }

  static Future<Database> _initUserDB(String key) async {
    final path = join(await getDatabasesPath(), 'user.db');
    await _encryptIfPlaintext(path, key);
    return openDatabase(
      path,
      password: key,
      version: 1,
      onCreate: (db, version) {
        return db.execute(
          "CREATE TABLE users("
            "userId TEXT PRIMARY KEY,"
            "username TEXT,"
            "joinedTimestamp TEXT,"
            "lastSeen TEXT"
          ")",
        );
      },
    );
  }
  
  Future<void> markMessageSent(String messageId) async {
    await messageDb.update(
      "messages",
      { "pending": 0 },
      where: "messageId = ?",
      whereArgs: [messageId]
    );
  }

  // Haken der eigenen Nachrichten; nie zurücksetzen, Meldungen können sich überholen
  Future<void> applyReceipts(List<dynamic> receipts) async {
    final batch = messageDb.batch();
    for (final dynamic r in receipts) {
      batch.rawUpdate("UPDATE messages SET status = ? WHERE messageId = ? AND status < ?", [r["status"], r["messageId"], r["status"]]);
    }
    await batch.commit(noResult: true);
  }

  /// Liefert, wie viele Nachrichten neu als gelesen markiert wurden.
  Future<int> markChatRead(int chatId, String ownUserId) {
    return messageDb.update("messages", {"status": 1},
        where: "chatId = ? AND senderId != ? AND status = 0", whereArgs: [chatId, ownUserId]);
  }

  // Gelesen, aber vom Server noch nicht bestätigt
  Future<List<String>> getUnconfirmedReads(String ownUserId) async {
    final rows = await messageDb.query("messages",
        columns: ["messageId"], where: "senderId != ? AND status = 1", whereArgs: [ownUserId]);
    return [for (final row in rows) row["messageId"] as String];
  }

  Future<void> insertChatIntoDb(ChatModel chat) async {
    // ignore: Chat kann per Erstellung, Beitritt und Sync mehrfach ankommen
    await chatDb.insert('chats', chat.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> insertMessageIntoDb(MessageModel message) async {
    // ignore: dieselbe Nachricht kann per broadcast_message und per sync_messages kommen
    await messageDb.insert('messages', message.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  /// Für den Hintergrund-Isolate: eigene Verbindung, denn eine geteilte würde er der laufenden App schließen.
  /// Ohne vorhandene, verschlüsselte Datenbank passiert nichts; Anlegen und Umwandeln ist Sache der App.
  static Future<void> insertFromBackground(MessageModel message, SecureStorageService secureStorage) async {
    final key = await secureStorage.getToken("dbKey");
    final file = File(join(await getDatabasesPath(), 'msg.db'));
    if (key.isEmpty || !await file.exists() || await isPlaintext(file)) return;

    final db = await openDatabase(file.path, password: key, singleInstance: false);
    try {
      await db.insert('messages', message.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
    } finally {
      await db.close();
    }
  }

  // Eine Transaktion statt einer je Nachricht: beim Sync um ein Vielfaches schneller
  Future<void> insertMessagesIntoDb(List<MessageModel> messages) async {
    final batch = messageDb.batch();
    for (final message in messages) {
      batch.insert('messages', message.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  // Wie insertChatIntoDb/addUserToChat, aber gesammelt für den Sync nach dem Login
  Future<void> insertChatsWithMembers(List<ChatModel> chats, List<(int, UserModel)> members) async {
    final userBatch = userDb.batch();
    final chatBatch = chatDb.batch();
    for (final chat in chats) {
      chatBatch.insert('chats', chat.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final (chatId, user) in members) {
      userBatch.insert('users', user.exportJson(), conflictAlgorithm: ConflictAlgorithm.replace);
      chatBatch.insert('chat_users', {'chatId': chatId, 'userId': user.userId}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await userBatch.commit(noResult: true);
    await chatBatch.commit(noResult: true);
  }

  /// Lokale Chats, die es auf dem Server nicht mehr gibt. createdTimestamp zählt mit, weil der Server
  /// die chatId eines gelöschten Chats neu vergibt.
  @visibleForTesting
  static List<int> deletedChatIds(List<ChatModel> local, List<dynamic> serverChats) {
    final known = {for (final c in serverChats) (c["chatId"], c["createdTimestamp"])};
    return [for (final c in local) if (!known.contains((c.chatId, c.createdTimestamp))) c.chatId];
  }

  /// Entfernt auf dem Server gelöschte Chats samt Nachrichten und liefert ihre IDs.
  Future<List<int>> removeDeletedChats(List<dynamic> serverChats) async {
    final ids = deletedChatIds(await loadAllChats(), serverChats);
    for (final id in ids) {
      // Chat zuletzt: bricht es vorher ab, räumt der nächste Sync weiter auf
      await messageDb.delete("messages", where: "chatId = ?", whereArgs: [id]);
      await chatDb.delete("chat_users", where: "chatId = ?", whereArgs: [id]);
      await chatDb.delete("chats", where: "chatId = ?", whereArgs: [id]);
    }
    return ids;
  }

  Future<void> insertUserIntoDb(UserModel user) async {
    await userDb.insert('users', user.exportJson(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> addUserToChat(int chatId, UserModel user) async {
    await insertUserIntoDb(user);
    await chatDb.insert(
      'chat_users',
      {'chatId': chatId, 'userId': user.userId},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<UserModel>> getUsersForChat(int chatId) async {
    final List<Map<String, dynamic>> mappings = await chatDb.query(
      'chat_users',
      where: 'chatId = ?',
      whereArgs: [chatId],
    );

    final rows = await userDb.query(
      'users',
      where: 'userId IN (${List.filled(mappings.length, '?').join(',')})',
      whereArgs: [for (final m in mappings) m['userId']],
      orderBy: 'userId',
    );
    return [for (final row in rows) UserModel.fromJson(row)];
  }

  Future<List<ChatModel>> loadAllChats() async {
    final List<Map<String, dynamic>> maps = await chatDb.query("chats");
    return List<ChatModel>.generate(maps.length, (index) {
      return ChatModel.fromJson(maps[index]);
    });
  }

  /// Nachrichten eines Chats, ohne [chatId] die aller Chats.
  // messageId ist UUIDv7 → String-Sortierung = zeitliche Reihenfolge, auch für nachgeladene ältere Seiten
  Future<List<MessageModel>> loadMessages({int? chatId}) async {
    final List<Map<String, dynamic>> mappedMessages = await messageDb.query(
      'messages',
      where: chatId == null ? null : 'chatId = ?',
      whereArgs: chatId == null ? null : [chatId],
      orderBy: 'messageId',
    );
    return List<MessageModel>.generate(mappedMessages.length, (index) {
      return MessageModel.fromJson(mappedMessages[index]);
    });
  }

  Future<int> getLatestMessageId() async {
    final result = await messageDb.query(
      'messages',
      orderBy: 'messageId DESC',
    );
    final latestId = result.isNotEmpty ? result.first['messageId'] as int : 0;
    return latestId;
  }

  Future<List<UserModel>> loadAllUsers() async {
    final List<Map<String, dynamic>> maps = await userDb.query('users');
    return List<UserModel>.generate(maps.length, (i) {
      return UserModel.fromJson(maps[i]);
    });
  }

  // Server hat die ID vergeben (MESSAGE_ID_TAKEN): lokale Nachricht umbenennen und als gesendet markieren
  Future<void> replaceMessageId(String oldId, String newId) async {
    await messageDb.update("messages", {"messageId": newId, "pending": 0}, where: "messageId = ?", whereArgs: [oldId]);
  }

  Future<List<MessageModel>?> getPendingMessages() async {
    final List<Map<String, dynamic>> mappedMessages = await messageDb.query(
      'messages',
      where: 'pending = ?',
      whereArgs: [1],
    );
    if (mappedMessages.isEmpty) return null;
    return List<MessageModel>.generate(mappedMessages.length, (index) {
      return MessageModel.fromJson(mappedMessages[index]);
    });
  }

  Future<void> clearAll() async {
    await chatDb.delete("chats");
    await chatDb.delete("chat_users");
    await messageDb.delete("messages");
    await userDb.delete("users");
  }
}