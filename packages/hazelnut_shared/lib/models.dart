class ChatModel {
  final int    chatId;
  final String chatName;
  final String chatAuth;
  final String createdById;
  final String createdByName;
  final String createdTimestamp;
  List<UserModel> users = [];

  ChatModel({
    required this.chatId,
    required this.chatName,
    required this.chatAuth,
    required this.createdById,
    required this.createdByName,
    required this.createdTimestamp,
  });

  factory ChatModel.fromJson(Map<String, dynamic> json) {
    return ChatModel(
      chatId:            json["chatId"],
      chatName:          json["chatName"],
      chatAuth:          json["chatAuth"],
      createdById:       json["createdById"],
      createdByName:     json["createdByName"],
      createdTimestamp:  json["createdTimestamp"],
    );
  }

  Map<String, dynamic> exportJson() {
    return {
      "chatId":           chatId,
      "chatName":         chatName,
      "chatAuth":         chatAuth,
      "createdById":      createdById,
      "createdByName":    createdByName,
      "createdTimestamp": createdTimestamp,
    };
  }
}

class MessageModel {
  String messageId;
  final int chatId;
  final String senderId;
  final String senderName;
  final String text;
  final String sentTimestamp;
  final String receivedTimestamp;
  
  int pending = 1;

  /// Eigene Nachricht: 0 = gesendet, 1 = von allen empfangen, 2 = von allen gelesen.
  /// Fremde Nachricht: 0 = ungelesen, 1 = gelesen, 2 = gelesen und vom Server bestätigt.
  final int status;

  MessageModel({
    required this.messageId,
    required this.chatId,
    required this.text,
    required this.senderId,
    required this.senderName,
    required this.sentTimestamp,
    required this.receivedTimestamp,
    required this.pending,
    this.status = 0,
  });

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      messageId:         json["messageId"],
      pending:           json["pending"],
      chatId:            json["chatId"],
      text:              json["text"],
      senderId:          json["senderId"],
      senderName:        json["senderName"],
      sentTimestamp:     json["sentTimestamp"],
      receivedTimestamp: "",
      status:            json["status"] ?? 0,
    );
  }

  Map<String, dynamic> exportJson() {
    return {
      "messageId":         messageId,
      "pending":           pending,
      "chatId":            chatId,
      "senderId":          senderId,
      "senderName":        senderName,
      "text":              text,
      "sentTimestamp":     sentTimestamp,
      "receivedTimestamp": receivedTimestamp,
      "status":            status,
    };
  }
}

class UserModel {
  final String userId;
  final String username;
  final String joinedTimestamp;
  final String lastSeen;
  bool online;

  UserModel({
    required this.userId,
    required this.username,
    required this.joinedTimestamp,
    required this.lastSeen,
    this.online = false,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      userId:           json["userId"],
      username:         json["username"],
      joinedTimestamp:  json["joinedTimestamp"],
      lastSeen:         json["lastSeen"],
      online:           json["online"] ?? false,
    );
  }

  Map<String, dynamic> exportJson() {
    return {
      "userId":           userId,
      "username":         username,
      "joinedTimestamp":  joinedTimestamp,
      "lastSeen":         lastSeen,
    };
  }
}