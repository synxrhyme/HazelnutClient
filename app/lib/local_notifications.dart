import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:hazelnut/main.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/push_message.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/pages/chat_screen.dart';

const _initSettings = InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher'));

/// Meldet die Chats bei Android als Unterhaltungen an, damit ihre Benachrichtigungen oben stehen (Gegenstück: MainActivity.kt).
void publishChatShortcuts(List<ChatModel> chats) =>
    const MethodChannel('hazelnut/chat_shortcuts')
        .invokeMethod('set', {for (final chat in chats) "${chat.chatId}": chat.chatName})
        .catchError((e) => debugPrint("[Push] Chats nicht angemeldet: $e"));

Future<void> _lastPush = Future.value();

/// Läuft in eigener Isolate, wenn die App im Hintergrund oder beendet ist.
/// Nacheinander: gleichzeitige Pushes würden sich sonst gegenseitig aus der Benachrichtigung ihres Chats verdrängen.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessageHandler(RemoteMessage message) => _lastPush = _lastPush
    .then((_) => _handleBackgroundMessage(message))
    .catchError((e) => debugPrint("[Push] Nicht angezeigt: $e"));

Future<void> _handleBackgroundMessage(RemoteMessage message) async {
  final data = message.data;
  if (data["type"] != "new_message") return;

  WidgetsFlutterBinding.ensureInitialized();
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(_initSettings);

  // Der Server kennt den Schlüssel noch nicht (App seit dem Update nicht geöffnet)
  if (data["data"] == null) return _showWithoutContent(plugin, data["chatName"]);

  final secureStorage = SecureStorageService();
  final PushMessage? push;
  try {
    push = await PushMessage.decrypt(data, secureStorage);
  } catch (e) {
    debugPrint("[Push] Inhalt nicht lesbar: $e");
    return _showWithoutContent(plugin, null);
  }
  if (push == null) return;

  // Erst anzeigen: das Speichern kann auf die Datenbank der laufenden App warten
  await _showMessage(plugin, push);
  if (push.truncated) return;
  try {
    await DatabaseService.insertFromBackground(push.message, secureStorage);
  } catch (e) {
    debugPrint("[Push] Nachricht nicht gespeichert, der nächste Sync holt sie: $e");
  }
}

NotificationDetails _details([StyleInformation? style, String? shortcutId]) => NotificationDetails(
  android: AndroidNotificationDetails(
    'default_channel_id',
    'Standard',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.message,
    icon: '@drawable/notification_icon',
    styleInformation: style,
    shortcutId: shortcutId,
  ),
);

Future<void> _showMessage(FlutterLocalNotificationsPlugin plugin, PushMessage push) async {
  final message = push.message;
  // Noch sichtbare Nachrichten des Chats bleiben in derselben Benachrichtigung stehen
  final shown = await plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.getActiveNotificationMessagingStyle(message.chatId);

  await plugin.show(
    message.chatId,
    push.chatName,
    "${message.senderName}: ${message.text}",
    _details(MessagingStyleInformation(
      const Person(name: "Du"),
      conversationTitle: push.chatName,
      groupConversation: true,
      messages: [
        ...?shown?.messages,
        Message(
          message.text,
          DateTime.tryParse(message.sentTimestamp) ?? DateTime.now(),
          Person(key: message.senderId, name: message.senderName),
        ),
      ]..sort((a, b) => a.timestamp.compareTo(b.timestamp)), // FCM garantiert keine Reihenfolge
    ), "chat_${message.chatId}"),
    payload: "${message.chatId}",
  );
}

// ID -1: chatIds beginnen bei 0
Future<void> _showWithoutContent(FlutterLocalNotificationsPlugin plugin, String? chatName) =>
    plugin.show(-1, "Hazelnut", chatName == null ? "Neue Nachricht" : "Neue Nachricht in $chatName", _details());

class ChatNotifications {
  ChatNotifications(this.dependencies, this.messageProvider);

  final AppDependencies dependencies;
  final MessageProvider messageProvider;

  Future<void> init() async {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(_initSettings, onDidReceiveNotificationResponse: _openChat);
    FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp != true) return;
    await WidgetsBinding.instance.endOfFrame; // vorher gibt es noch keinen Navigator
    _openChat(launch!.notificationResponse);
  }

  void _openChat(NotificationResponse? response) {
    final chatId = int.tryParse(response?.payload ?? "");
    if (chatId == null || routeObserver.currentRoute?.settings.name == "chatId_$chatId") return;

    navigatorKey.currentState?.push(
      PageRouteBuilder(
        transitionDuration: Duration(milliseconds: 500),
        settings: RouteSettings(name: "chatId_$chatId"),
        pageBuilder: (context, animation, secondaryAnimation) => ChatScreen(chatId: chatId),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          final tween = Tween(begin: begin, end: end);
          final curvedAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeInOut,
          );

          return SlideTransition(
            position: tween.animate(curvedAnimation),
            child: child,
          );
        },
      )
    );
  }

  // Bei offener App keine Systembenachrichtigung, die Badges genügen
  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    if (message.data["data"] == null) return;
    try {
      final push = await PushMessage.decrypt(message.data, dependencies.secureStorageService);
      if (push == null || push.truncated) return;
      await dependencies.databaseService.insertMessageIntoDb(push.message);
      await messageProvider.loadChat(push.message.chatId);
    } catch (e) {
      debugPrint("[Push] Nachricht nicht gespeichert, der nächste Sync holt sie: $e");
    }
  }
}
