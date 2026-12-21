import 'package:hazelnut_logic/preferences_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:hazelnut_shared/models.dart';

class DatabaseService {
  DatabaseService._(this._preferences, this.chatDb, this.messageDb, this.userDb);

  // ignore: unused_field -- will later be used for encryption of the database
  final PreferencesService _preferences;

  final Database chatDb;
  final Database messageDb;
  final Database userDb;

  static Future<DatabaseService> create({required PreferencesService preferences}) async {
    final chatDb = await _initChatDB();
    final messageDb = await _initMessageDB();
    final userDb = await _initUserDB();
    return DatabaseService._(preferences, chatDb, messageDb, userDb);
  }

  static Future<Database> _initChatDB() async {
    final path = join(await getDatabasesPath(), 'chat.db');
    return openDatabase(
      path,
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

  static Future<Database> _initMessageDB() async {
    final path = join(await getDatabasesPath(), 'msg.db');
    return openDatabase(
      path,
      version: 1,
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
            "receivedTimestamp TEXT"
          ")",
        );
      },
    );
  }

  static Future<Database> _initUserDB() async {
    final path = join(await getDatabasesPath(), 'user.db');
    return openDatabase(
      path,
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

  Future<void> insertChatIntoDb(ChatModel chat) async {
    // ignore: Chat kann per Erstellung, Beitritt und Sync mehrfach ankommen
    await chatDb.insert('chats', chat.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> insertMessageIntoDb(MessageModel message) async {
    // ignore: dieselbe Nachricht kann per broadcast_message und per sync_messages kommen
    await messageDb.insert('messages', message.exportJson(), conflictAlgorithm: ConflictAlgorithm.ignore);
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

    final List<UserModel> users = [];
    for (final m in mappings) {
      final List<Map<String, dynamic>> rows = await userDb.query(
        'users',
        where: 'userId = ?',
        whereArgs: [m['userId']],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        users.add(UserModel.fromJson(rows.first));
      }
    }
    return users;
  }

  Future<List<ChatModel>> loadAllChats() async {
    final List<Map<String, dynamic>> maps = await chatDb.query("chats");
    return List<ChatModel>.generate(maps.length, (index) {
      return ChatModel.fromJson(maps[index]);
    });
  }

  Future<List<MessageModel>> loadMessagesForChat(int chatId) async {
    final List<Map<String, dynamic>> mappedMessages = await messageDb.query(
      'messages',
      where: 'chatId = ?',
      whereArgs: [chatId],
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

  // Ungelesen = fremde Nachrichten nach dem letzten Öffnen des Chats (ISO-UTC-Strings sind lexikografisch sortierbar)
  Future<int> countUnread(int chatId, String ownUserId, String readSince) async {
    final rows = await messageDb.rawQuery(
      "SELECT COUNT(*) AS c FROM messages WHERE chatId = ? AND senderId != ? AND sentTimestamp > ?",
      [chatId, ownUserId, readSince],
    );
    return (rows.first["c"] as int?) ?? 0;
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