import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/util.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/components/message_list.dart';
import 'package:hazelnut_ui/components/notification_icon.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hazelnut_ui/format.dart';
import 'package:hazelnut_ui/theme.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final int chatId;
  const ChatScreen({super.key, required this.chatId});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> with WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();

  late final SecureStorageService secureStorage;
  late final PreferencesService preferencesService;
  late final DatabaseService databaseService;
  late final WebSocketService webSocketService;
  late final MessageProvider messageProvider;
  late final ChatProvider chatProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    secureStorage = ref.watch(appDependenciesProvider).secureStorageService;
    preferencesService = ref.watch(appDependenciesProvider).prefsService;
    databaseService = ref.watch(appDependenciesProvider).databaseService;
    webSocketService = ref.watch(appDependenciesProvider).webSocketService;

    messageProvider = ref.watch(messageProviderProvider);
    chatProvider = ref.watch(chatProviderProvider);

    Future.microtask(() async {
      await messageProvider.loadAll();
      await _markRead();
      await preferencesService.setInt("chat_${widget.chatId}", 0);
      rebuildNotificationNumberTrigger.value++;
      await FlutterLocalNotificationsPlugin().cancel(widget.chatId);
    });
  }

  Future<void> _markRead() async {
    await preferencesService.setString("read_${widget.chatId}", DateTime.now().toUtc().toIso8601String());
    rebuildNotificationNumberTrigger.value++;
  }

  // Absendern melden, dass die Nachrichten dieses Chats gelesen sind, aber nur, wenn man sie wirklich sieht
  Future<void> _reportRead() async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    await databaseService.markChatRead(widget.chatId, await secureStorage.getToken("userId"));
    await webSocketService.sendReadReceipts();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reportRead();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _markRead(); // auch beim Verlassen: im offenen Chat angekommene Nachrichten gelten als gelesen
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Future.microtask(() async => await messageProvider.loadAll());
  }

  void _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final safeMessage = sanitizeRawInput(text, maxLength: 65536);
    // Server nimmt nur 10-KB-Frames: verschlüsselt + base64 (4/3) + Token/Metadaten passen damit sicher rein
    if (utf8.encode(jsonEncode(safeMessage)).length > 6000) {
      ref.read(appDependenciesProvider).webSocketBus.emit("SHOW_SNACKBAR", {
        "severity": "error",
        "title": "Nachricht ist zu lang",
      });
      return;
    }

    final timestamp = DateTime.now().toUtc();

    final messageData = {
      "messageId":     generateUniqueMessageId(timestamp),
      "pending":       1,
      "chatId":        widget.chatId,
      "text":          safeMessage.toString(),
      "senderId":      await secureStorage.getToken("userId"),
      "senderName":    await secureStorage.getToken("username"),
      "sentTimestamp": timestamp.toIso8601String(),
    };

    try {
      await databaseService.insertMessageIntoDb(MessageModel.fromJson(messageData));
      messageProvider.loadAll();
    }

    catch (error) {
      debugPrint("Error saving message: $error");

      if (error.toString().contains("UNIQUE constraint failed")) {  // messageId not unique
        String newMessageId = generateUniqueMessageId(timestamp);
        
        if (newMessageId == messageData["messageId"]) { // for the MINIMAL chances of 2 collisions
          debugPrint("New message ID is the same as the old one, generating a new one");
          newMessageId = generateUniqueMessageId(timestamp);
        }

        messageData["messageId"] = newMessageId;
        await databaseService.insertMessageIntoDb(MessageModel.fromJson(messageData));
        messageProvider.loadAll();
      }
      
      else {
        // idk
        return;
      }
    }

    final message = {
      "header": "new_message",
      "body": messageData
    };

    webSocketService.sendMessage(jsonEncode(message));

    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    final FocusNode focusNode = FocusNode();

    // Nach jedem Laden (Öffnen, neue Nachricht, Sync)
    ref.listen(messageProviderProvider, (_, _) => _reportRead());

    // watch statt initState-Referenz: loadChats() (z. B. chat_member_joined) baut neu, Drawer lädt Nutzer neu
    final List<ChatModel>  chats  = ref.watch(chatProviderProvider).chats;
    // chatId ist die Server-ID, nicht der Listenindex
    final ChatModel?       chat   = chats.where((c) => c.chatId == widget.chatId).firstOrNull;
    if (chat == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: theme.neutral.shade800,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 60,
        titleSpacing: 0,
        backgroundColor: theme.neutral.shade700,
        shape: Border(bottom: BorderSide(color: theme.neutral.shade300!)),
        leading: IconButton(
          tooltip: "Zurück",
          icon: Icon(Icons.arrow_back_rounded, color: theme.text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            LetterAvatar(name: chat.chatName, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chat.chatName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.text, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  FutureBuilder(
                    future: databaseService.getUsersForChat(widget.chatId),
                    builder: (context, snap) {
                      // chat_users enthält nur die anderen Mitglieder → +1 für einen selbst
                      final n = (snap.data?.length ?? 0) + 1;
                      return Text(
                        n == 1 ? "Nur du" : "$n Mitglieder",
                        style: TextStyle(color: theme.muted, fontSize: 13),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Builder(
            builder: (context) => IconButton(
              tooltip: "Mitglieder anzeigen",
              icon: Icon(Icons.group_outlined, color: theme.text),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: MessageList(chatId: widget.chatId)),
          Container(
            decoration: BoxDecoration(
              color: theme.neutral.shade700,
              border: Border(top: BorderSide(color: theme.neutral.shade300!)),
            ),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: focusNode,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(color: theme.text, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: "Nachricht schreiben",
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(23), borderSide: BorderSide(color: theme.neutral.shade300!)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(23), borderSide: BorderSide(color: theme.neutral.shade300!)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(23), borderSide: BorderSide(color: theme.neutral.shade200!)),
                      ),
                      onTapOutside: (event) => focusNode.unfocus(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    tooltip: "Senden",
                    onPressed: _sendMessage,
                    style: IconButton.styleFrom(backgroundColor: theme.accent.shade500, minimumSize: const Size(46, 46)),
                    icon: Icon(Icons.send_rounded, size: 20, color: theme.onAccent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      endDrawerEnableOpenDragGesture: false,
      drawer: Drawer(
        backgroundColor: theme.neutral.shade600,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
        ),
        child: SafeArea(
          top: true,
          bottom: true,
          child: FutureBuilder(
            future: databaseService.getUsersForChat(widget.chatId),
            builder: (context, asyncSnapshot) {
              return Column(
                children: [
                  ExpansionTile(
                    leading: Icon(Icons.key_rounded, color: theme.text),
                    title: const Text("Chat-Passwort anzeigen"),
                    shape: const Border(),
                    expandedAlignment: Alignment.centerLeft,
                    childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    children: [
                      // Der Server kennt nur den Hash; nach reinem Sync ist das Feld leer
                      SelectableText(chat.chatAuth.isEmpty ? "Auf diesem Gerät nicht gespeichert" : chat.chatAuth),
                    ],
                  ),
                  Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Text("Mitglieder", style: Theme.of(context).textTheme.headlineSmall),
                  ),
                  Expanded(
                    child: asyncSnapshot.data?.isEmpty ?? true ? 
                    
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.person_off_rounded, color: theme.text!, size: 40),
                        SizedBox(height: 15),
                        Text(
                          "Du bist der einzige hier",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.text!,
                            fontFamily: "Manrope",
                            fontSize: 15,
                          ),
                        ),
                      ],
                    )
                
                    :
                    
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: ListView.builder(
                        itemCount: asyncSnapshot.data?.length ?? 0,
                        itemBuilder: (context, index) {
                          return Container(
                            width: double.infinity,
                            margin: EdgeInsets.only(top: 5, bottom: 5, left: 10, right: 10),
                            height: 50,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.start,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                LetterAvatar(name: asyncSnapshot.data?[index].username ?? "?", size: 40),
                                SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        asyncSnapshot.data?[index].username ?? "Unbekannt",
                                        style: TextStyle(
                                          color: theme.text!,
                                          fontFamily: "Manrope",
                                          fontSize: 16,
                                        ),
                                      ),
                                      Text(
                                        asyncSnapshot.data?[index].online ?? false ? "Online" : "Offline",
                                        style: TextStyle(
                                          color: theme.text!.withAlpha(200),
                                          fontFamily: "Manrope",
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () {
                                    final joinedDate = DateTime.parse(asyncSnapshot.data?[index].joinedTimestamp ?? DateTime.now().toIso8601String());
                                    
                                    showMenu<String>(
                                      context: context,
                                      position: RelativeRect.fromLTRB(100, 100, 0, 0), // x, y Koordinaten
                                      items: [
                                        PopupMenuItem(
                                          child: RichText(
                                            text: TextSpan(
                                              text: "Username:  ",
                                              style: TextStyle(
                                                color: theme.text!,
                                                fontFamily: "Manrope",
                                                fontSize: 14,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: asyncSnapshot.data?[index].username,
                                                  style: TextStyle(
                                                    color: theme.text!,
                                                    fontFamily: "Manrope",
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ]
                                            ),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          child: RichText(
                                            text: TextSpan(
                                              text: "User-ID:  ",
                                              style: TextStyle(
                                                color: theme.text!,
                                                fontFamily: "Manrope",
                                                fontSize: 14,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: asyncSnapshot.data?[index].userId,
                                                  style: TextStyle(
                                                    color: theme.text!,
                                                    fontFamily: "Manrope",
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ]
                                            ),
                                          ),
                                        ),
                                        PopupMenuItem(child: Flexible(
                                          child: RichText(
                                            text: TextSpan(
                                              style: TextStyle(
                                                color: theme.text!,
                                                fontFamily: "Manrope",
                                                fontSize: 14,
                                              ),
                                              text: "Beigetreten am:",
                                              children: [
                                                TextSpan(
                                                  text: " ${joinedDate.day.toString().padLeft(2, '0')}.${joinedDate.month.toString().padLeft(2, '0')}.${joinedDate.year}",
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: theme.text!,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text: " um ",
                                                  style: TextStyle(
                                                    color: theme.text!,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text: "${joinedDate.hour.toString().padLeft(2, '0')}:${joinedDate.minute.toString().padLeft(2, '0')}",
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: theme.text!,
                                                  ),
                                                )
                                              ],
                                            ),
                                          ),
                                        )),
                                        PopupMenuItem(
                                          child: RichText(
                                            text: TextSpan(
                                              text: "Online:  ",
                                              style: TextStyle(
                                                color: theme.text!,
                                                fontFamily: "Manrope",
                                                fontSize: 14,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: asyncSnapshot.data?[index].online ?? false ? "Ja" : "Nein",
                                                  style: TextStyle(
                                                    color: theme.text!,
                                                    fontFamily: "Manrope",
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ]
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                  child: SizedBox(
                                    width: 50,
                                    height: double.infinity,
                                    child: Icon(
                                      Icons.info_outline_rounded,
                                      color: theme.text!.withAlpha(200),
                                    )
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                      ),
                    ),
                  ),
                ],
              );
            }
          ),
        ),
      ),
    );
  }
}