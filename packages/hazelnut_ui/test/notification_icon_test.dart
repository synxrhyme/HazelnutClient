import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/components/notification_icon.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage implements SecureStorageService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Db implements DatabaseService {
  @override
  Future<List<ChatModel>> loadAllChats() async => [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Deps implements AppDependencies {
  _Deps(this.prefsService);
  @override
  final PreferencesService prefsService;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Messages extends MessageProvider {
  _Messages() : super(_Storage(), _Db(), WebSocketBus());
  @override
  String? get userId => "ich";
  @override
  List<MessageModel> messagesForChat(int chatId) => [
    for (final (sender, day, status) in [("andere", 1, 0), ("andere", 3, 0), ("andere", 4, 0), ("ich", 5, 0), ("andere", 5, 1), ("andere", 5, 2)])
      MessageModel(messageId: "$day", chatId: chatId, text: "", senderId: sender, senderName: "",
          sentTimestamp: "2026-12-0${day}T10:00:00.000Z", receivedTimestamp: "", pending: 0, status: status),
  ];
}

void main() {
  testWidgets("Zähler: nur fremde, ungelesene Nachrichten nach der Lesemarke, sofort im ersten Frame", (tester) async {
    SharedPreferences.setMockInitialValues({"read_1": "2026-12-02T10:00:00.000Z"});
    final prefs = await PreferencesService.create();
    final messages = _Messages();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDependenciesProvider.overrideWithValue(_Deps(prefs)),
        messageProviderProvider.overrideWith((ref) => messages),
      ],
      child: MaterialApp(theme: lightMode, home: const NotificationsReceivedIcon(chatId: 1)),
    ));
    expect(find.text("2"), findsOneWidget);

    await prefs.setString("read_1", "2026-12-06T10:00:00.000Z");
    messages.notifyListeners();
    await tester.pump();
    expect(find.byType(Text), findsNothing);
  });
}
