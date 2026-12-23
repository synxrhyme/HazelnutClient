import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:hazelnut/main.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/loading_provider.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_shared/status_codes.dart';
import 'package:hazelnut_ui/pages/main_page.dart';
import 'package:hazelnut_ui/snackbar_utils.dart';
import 'package:hazelnut_ui/theme.dart';

void onMessage(Map<String, dynamic> data) async {
  // Nur Header + Code: der Body kann Auth-/Refresh-Token enthalten (registration_response, refresh_response)
  debugPrint("[WS] ${data["header"]} statusCode=${data["statusCode"]}");

  final AppDependencies dependencies = container.read(appDependenciesProvider);
  final WebSocketService webSocketService = dependencies.webSocketService;
  final CustomColors theme = Theme.of(rootScaffoldMessengerKey.currentContext!).extension<CustomColors>()!;

  //-- check message json format

  final LoadingService loader = container.read(loadingServiceProvider);
  final int? statusCode = data["statusCode"];

  // Auth- und Serverfehler gelten für jede Aktion → vor dem Header-Switch auswerten.
  // Der Server schickt dabei den regulären Antwort-Header der Aktion und die
  // Originalanfrage in "action" (ohne Credentials) für den Retry nach dem Refresh.
  if (StatusCodes.needsTokenRefresh(statusCode)) {
    final action = data["action"];
    webSocketService.refreshForAction(action is Map ? Map<String, dynamic>.from(action) : null);
    return;
  }

  if (statusCode == StatusCodes.AUTH_USER_NOT_FOUND) {
    debugPrint("User not found, signing out");
    loader.hide();
    container.read(authServiceProvider).signOut();

    showAnimatedSnackbarGlobal(
      navigatorKey: navigatorKey,
      icon: Icons.error_outline_rounded,
      color1: theme.warning.shade500!,
      color2: theme.warning.shade400!,
      title: "User unbekannt",
      heightOffset: 50,
    );

    return;
  }

  if (statusCode == StatusCodes.UNKNOWN_ERROR) {
    debugPrint("Server error for ${data["header"]}");
    loader.hide();

    showAnimatedSnackbarGlobal(
      navigatorKey: navigatorKey,
      icon: Icons.error_outline_rounded,
      color1: theme.error.shade500!,
      color2: theme.error.shade400!,
      title: "Serverfehler, bitte erneut versuchen",
      heightOffset: 50,
    );

    return;
  }

  final DatabaseService databaseService = dependencies.databaseService;

  final ChatProvider chatProvider = container.read(chatProviderProvider);
  final MessageProvider messageProvider = container.read(messageProviderProvider);

  switch (data["header"]) {
    case "registration_response": handleRegistrationResponse(data, dependencies);

    // Antwort auf sync_messages (wird nach jedem erfolgreichen Login gesendet):
    // alle Nachrichten, die der Server für uns noch als "nicht empfangen" führt.
    // body.messages: [{ messageId, chatId, senderId, senderName, text, sentTimestamp }]
    case "sync_messages_response": {
      if (data["statusCode"] != StatusCodes.SUCCESS) break;

      // Der Server schickt immer alle eigenen Chats → was fehlt, wurde gelöscht. Vor dem Einfügen, wegen neu vergebener chatIds.
      final List<dynamic> chats = (data["body"]?["chats"] as List<dynamic>?) ?? [];
      if (data["body"]?["chats"] != null) {
        final removed = await databaseService.removeDeletedChats(chats);
        if (removed.isNotEmpty) {
          navigatorKey.currentState?.popUntil((route) => route.isFirst); // evtl. ist ein gelöschter Chat offen
          await messageProvider.loadAll();
          await chatProvider.loadChats();
        }
      }

      // Mitglieder nachziehen, die beigetreten sind, während wir offline waren (nur ergänzen)
      final ownUserId = container.read(authServiceProvider).userId;
      final List<ChatModel> chatModels = [];
      final List<(int, UserModel)> members = [];
      for (final dynamic chat in chats) {
        final int chatId = chat["chatId"];
        // Chats, die lokal fehlen (selbst erstellt, Neuinstallation), anlegen
        if (chat["chatName"] != null) {
          chatModels.add(ChatModel.fromJson(Map<String, dynamic>.from(chat as Map)));
        }
        for (final dynamic rawUser in (chat["users"] as List<dynamic>? ?? [])) {
          final UserModel user = UserModel.fromJson(Map<String, dynamic>.from(rawUser as Map));
          if (user.userId != ownUserId) members.add((chatId, user));
        }
      }
      if (chats.isNotEmpty) {
        await databaseService.insertChatsWithMembers(chatModels, members);
        chatProvider.loadChats();
      }

      final List<dynamic> receipts = (data["body"]?["receipts"] as List<dynamic>?) ?? [];
      if (receipts.isNotEmpty) {
        await databaseService.applyReceipts(receipts);
        messageProvider.loadAll();
      }
      webSocketService.sendReadReceipts(); // offline Gelesenes nachmelden

      final List<dynamic> messages = (data["body"]?["messages"] as List<dynamic>?) ?? [];
      if (messages.isEmpty) break;

      final List<String> receivedIds = await storeMessages(databaseService, messages);

      messageProvider.loadAll();
      chatProvider.loadChats();

      // Gesammelt quittieren, damit der Server sie beim nächsten Sync nicht erneut liefert
      if (receivedIds.isNotEmpty) {
        webSocketService.sendMessage(jsonEncode({
          "header": "received_message",
          "body":   { "messageIds": receivedIds },
        }));
      }

      break;
    }

    case "chat_creation_response": {
      switch (data["statusCode"]) {
        case StatusCodes.CHAT_ALREADY_EXISTS: {
          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.error_outline_rounded,
            color1: theme.warning.shade500!,
            color2: theme.warning.shade400!,
            title: "Chatname schon vergeben",
            heightOffset: 50,
          );

          break;
        }

        case StatusCodes.SUCCESS: {
          // Ersteller ist serverseitig Mitglied → Chat sofort lokal anlegen
          await databaseService.insertChatIntoDb(ChatModel.fromJson(Map<String, dynamic>.from(data["body"] as Map)));
          chatProvider.loadChats();
          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.check_circle_outline_rounded,
            color1: theme.success.shade500!,
            color2: theme.success.shade500!,
            title: "Chaterstellung erfolgreich",
            heightOffset: 50,
          );

          break;
        }
      }

      loader.hide();
      break;
    }

    case "join_response": {      
      switch (data["statusCode"]) {
        case StatusCodes.CHAT_NOT_FOUND: {
          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.error_outline_rounded,
            color1: theme.warning.shade500!,
            color2: theme.warning.shade400!,
            title: "Kein Chatroom gefunden",
            heightOffset: 50,
          );

          break;
        }

        case StatusCodes.CHAT_WRONG_PASSWORD: {
          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.error_outline_rounded,
            color1: theme.warning.shade500!,
            color2: theme.warning.shade400!,
            title: "Falsches Passwort",
            heightOffset: 50,
          );

          break;
        }

        case StatusCodes.CHAT_ALREADY_JOINED: {
          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.error_outline_rounded,
            color1: theme.info.shade500!,
            color2: theme.info.shade400!,
            title: "Du bist bereits Mitglied",
            heightOffset: 50,
          );

          break;
        }

        case StatusCodes.SUCCESS: {
          final ChatModel chatModel = ChatModel.fromJson(data["body"]);
          chatProvider.addChat(chatModel);

          final List<Map<String,dynamic>> users = List<Map<String,dynamic>>.from(data["body"]["users"]);

          if (users.isNotEmpty) {
            for (final Map<String,dynamic> user_ in users) {
              final UserModel user = UserModel.fromJson(user_);
              if (user.userId != container.read(authServiceProvider).userId) {
                databaseService.addUserToChat(chatModel.chatId, user);
                chatProvider.loadChats();
              }
            }

            chatProvider.loadChats();
          }

          // Neueste Seite des Verlaufs; Duplikate ignoriert, keine Quittung (der Server trägt den Empfang selbst ein).
          // Ältere Seiten holt MessageList per fetch_history beim Hochscrollen.
          messageProvider.setHistoryHasMore(chatModel.chatId, data["body"]["hasMore"] == true);
          final List<dynamic> history = (data["body"]["messages"] as List<dynamic>?) ?? [];
          // Vor dem Speichern, sonst zeigt ein gleichzeitiges Neuladen kurz ein Badge
          await markHistoryRead(dependencies.prefsService, chatModel.chatId, history);
          if (history.isNotEmpty) {
            await storeMessages(databaseService, history);
            messageProvider.loadChat(chatModel.chatId);
            chatProvider.loadChats();
          }

          showAnimatedSnackbarGlobal(
            navigatorKey: navigatorKey,
            icon: Icons.check_circle_outline,
            color1: theme.success.shade500!,
            color2: theme.success.shade500!,
            title: "Erfolgreich beigetreten",
            heightOffset: 50,
          );

          navigatorKey.currentState?.pop();
          break;
        }
      }

      loader.hide();
      break;
    }

    case "message_response": {
      switch (data["statusCode"]) {
        // DB-Status hat WebSocketService schon aktualisiert
        case StatusCodes.SUCCESS: {
          messageProvider.loadChatsOf({data["body"]["messageId"]});
          break;
        }

        case StatusCodes.MESSAGE_ID_TAKEN: {
          messageProvider.loadChatsOf({data["body"]["oldMessageId"]}); // im RAM steht noch die alte ID
          break;
        }
      }

      break;
    }

    case "received_message_response": {
      // Server antwortet hier nur bei Auth-Fehlern — die werden oben zentral behandelt.
    }

    // Neuer Haken-Stand eigener Nachrichten. body: { receipts[] { messageId, status }, receiversList }
    case "message_receipts": {
      final receipts = data["body"]["receipts"] as List<dynamic>;
      await databaseService.applyReceipts(receipts);
      messageProvider.loadChatsOf({for (final r in receipts) r["messageId"] as String});
      break;
    }

    // Server hat unsere Lesebestätigungen gespeichert → nicht erneut melden
    case "read_message_response": {
      await databaseService.applyReceipts([
        for (final id in data["body"]["messageIds"] as List<dynamic>) {"messageId": id, "status": 2},
      ]);
      break;
    }

    case "broadcast_message": {
      data["body"]["pending"] = 0;

      (data["body"] as Map).remove("receiversList");
      (data["body"] as Map).remove("_id");

      final MessageModel message = MessageModel.fromJson(data["body"]);
      await databaseService.insertMessageIntoDb(message);
      messageProvider.loadChat(message.chatId);
      
      final Map<String, dynamic> replyPayload = {
        "header": "received_message",
        "messageId": message.messageId,
      };

      webSocketService.sendMessage(jsonEncode(replyPayload));
      break;
    }

    // Server meldet: ein neuer User ist einem Chat beigetreten, in dem wir Mitglied sind.
    // body: { chatId, chatName, user { userId, username, joinedTimestamp, lastSeen }, receiversList }
    case "fetch_history_response": {
      final int? chatId = data["body"]?["chatId"];
      if (chatId == null) break;
      if (data["statusCode"] != StatusCodes.SUCCESS) {
        messageProvider.setHistoryHasMore(chatId, false); // Nicht-Mitglied/unbekannt: nicht weiter fragen
        break;
      }

      messageProvider.setHistoryHasMore(chatId, data["body"]["hasMore"] == true);
      final List<dynamic> history = data["body"]["messages"] as List<dynamic>? ?? [];
      await markHistoryRead(dependencies.prefsService, chatId, history);
      await storeMessages(databaseService, history);
      messageProvider.loadChat(chatId);
      break;
    }

    case "delete_account_response": {
      // Fehler 1–4 sind oben zentral behandelt; hier bleibt nur SUCCESS.
      loader.hide();
      if (statusCode == StatusCodes.SUCCESS) {
        await container.read(authServiceProvider).signOut(message: "Konto gelöscht");
      }
      break;
    }

    case "set_push_response": {
      if (statusCode == StatusCodes.SUCCESS) {
        await dependencies.secureStorageService.saveToken("fcmToken", confirmedPushToken(data["body"]));
      }
      break;
    }

    case "chat_member_joined": {
      final Map<String, dynamic> body = Map<String, dynamic>.from(data["body"]);
      final int chatId = body["chatId"];
      final UserModel user = UserModel.fromJson(Map<String, dynamic>.from(body["user"]));

      if (user.userId != container.read(authServiceProvider).userId) {
        await databaseService.addUserToChat(chatId, user);
        chatProvider.loadChats();
      }

      break;
    }
  }
}

/// Ein Token gilt erst mit gespeichertem Schlüssel als bestätigt, sonst meldet syncPush beides beim nächsten Start erneut.
String confirmedPushToken(Map<String, dynamic> body) => body["pushKeySaved"] == true ? body["fcmToken"] ?? "" : "";

/// Speichert Nachrichten vom Server gesammelt und liefert die IDs der gespeicherten.
/// Duplikate (z. B. schon per broadcast_message erhalten) werden ignoriert.
Future<List<String>> storeMessages(DatabaseService databaseService, List<dynamic> rawMessages) async {
  final List<MessageModel> messages = [];
  for (final dynamic raw in rawMessages) {
    try {
      messages.add(MessageModel.fromJson({...raw as Map<String, dynamic>, "pending": 0}));
    } catch (e) {
      debugPrint("Nachricht vom Server ist ungültig: $e");
    }
  }

  try {
    await databaseService.insertMessagesIntoDb(messages);
  } catch (e) {
    debugPrint("Nachrichten konnten nicht gespeichert werden: $e");
    return []; // nichts quittieren, der Server liefert sie beim nächsten Sync erneut
  }
  return [for (final message in messages) message.messageId];
}

/// Verlauf aus join_response/fetch_history gilt als gelesen: Lesemarke `read_<chatId>` (Basis von
/// des Ungelesen-Zählers) auf den neuesten Zeitstempel der Seite anheben, nie senken. Live/Sync-Nachrichten
/// danach sind neuer und zählen weiter als ungelesen.
Future<void> markHistoryRead(PreferencesService prefs, int chatId, List<dynamic> messages) async {
  String newest = "";
  for (final dynamic m in messages) {
    final String ts = (m["sentTimestamp"] ?? "").toString();
    if (ts.compareTo(newest) > 0) newest = ts;
  }
  final String current = await prefs.getString("read_$chatId") ?? "";
  if (newest.compareTo(current) > 0) await prefs.setString("read_$chatId", newest);
}

void handleRegistrationResponse(Map<String, dynamic> data, AppDependencies dependencies) async {
  final SecureStorageService secureStorage = dependencies.secureStorageService;
  final PreferencesService prefs = dependencies.prefsService;
  final WebSocketService webSocketService = dependencies.webSocketService;

  final CustomColors theme = Theme.of(rootScaffoldMessengerKey.currentContext!).extension<CustomColors>()!;

  switch (data["statusCode"]) {
    case StatusCodes.SUCCESS: {
      await secureStorage.saveToken("userId",       data["body"]["userId"].toString());
      await secureStorage.saveToken("username",     data["body"]["username"].toString());
      await secureStorage.saveToken("fcmToken",     confirmedPushToken(data["body"]));

      await secureStorage.saveToken("authToken",    data["body"]["authToken"].toString());

      await prefs.setBool("setupComplete", true);
      webSocketService.close(false);

      navigatorKey.currentState?.pushAndRemoveUntil(
        PageRouteBuilder(
          transitionDuration: Duration(milliseconds: 500),
          settings: RouteSettings(name: "homePage"),
          pageBuilder: (context, animation, secondaryAnimation) => HomePage(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final slide = Tween<Offset>(begin: Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeInOut));

            return SlideTransition(
              position: slide,
              child: child,
            );
          },
        ),
        (route) => false,
      );

      LoadingService loadingService = container.read(loadingServiceProvider);
      loadingService.hide();

      break;
    }

    case StatusCodes.USERNAME_TAKEN: {
      container.read(loadingServiceProvider).hide();
      showAnimatedSnackbarGlobal(
        navigatorKey: navigatorKey,
        icon: Icons.error_outline_rounded,
        color1: theme.warning.shade500!,
        color2: theme.warning.shade400!,
        title: "Username schon vergeben!",
        heightOffset: 50,
      );

      break;
    }

    case StatusCodes.APP_ALREADY_REGISTERED: {
      container.read(loadingServiceProvider).hide();
      showAnimatedSnackbarGlobal(
        navigatorKey: navigatorKey,
        icon: Icons.error_outline_rounded,
        color1: theme.warning.shade500!,
        color2: theme.warning.shade400!,
        title: "Diese App wurde\nschon registriert??", // How did this happen?
        heightOffset: 50,
      );

      break;
    }

    case StatusCodes.FCM_TOKEN_MISSING: {
      container.read(loadingServiceProvider).hide();
      showAnimatedSnackbarGlobal(
        navigatorKey: navigatorKey,
        icon: Icons.error_outline_rounded,
        color1: theme.warning.shade500!,
        color2: theme.warning.shade400!,
        title: "Push-Dienst nicht erreichbar,\nbitte später erneut versuchen",
        heightOffset: 50,
      );

      break;
    }
  }
}