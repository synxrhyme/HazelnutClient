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
import 'package:hazelnut_ui/pages/main_page.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage implements SecureStorageService {
  @override
  Future<String> getToken(String key) async => "ich";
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
  final SecureStorageService secureStorageService = _Storage();
  @override
  final DatabaseService databaseService = _Db();
  @override
  final WebSocketBus webSocketBus = WebSocketBus();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Messages extends MessageProvider {
  _Messages() : super(_Storage(), _Db(), WebSocketBus());
  final Map<int, List<MessageModel>> chats = {1: [], 2: []};
  @override
  Iterable<int> get chatIds => chats.keys;
  @override
  List<MessageModel> messagesForChat(int chatId) => chats[chatId]!;

  void receive(int chatId, String id) {
    chats[chatId]!.add(MessageModel(messageId: id, chatId: chatId, text: "", senderId: "andere", senderName: "",
        sentTimestamp: "2026-12-01T10:00:00.000Z", receivedTimestamp: "", pending: 0));
    notifyListeners();
  }
}

void main() {
  testWidgets("Badge an Chats: Summe aller Chats, Öffnen der Seite setzt zurück, danach wieder ab 1", (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messages = _Messages();
    final deps = _Deps(await PreferencesService.create());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        messageProviderProvider.overrideWith((ref) => messages),
      ],
      child: MaterialApp(theme: lightMode, home: const HomePage()),
    ));
    await tester.pumpAndSettle();

    int badge() {
      final widget = tester.widget<Badge>(find.descendant(of: find.byType(NavigationBar), matching: find.byType(Badge)).first);
      return widget.isLabelVisible ? int.parse((widget.label as Text).data!) : 0;
    }
    Future<void> open(String page) async {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(page)));
      await tester.pumpAndSettle();
    }

    messages.receive(1, "a"); // auf der Chats-Seite angekommen: zählt nie
    await tester.pumpAndSettle();
    await open("Erstellen");
    expect(badge(), 0);

    messages.receive(1, "b");
    messages.receive(2, "c");
    await tester.pumpAndSettle();
    expect(badge(), 2);

    await open("Chats"); // nichts gelesen
    await open("Erstellen");
    expect(badge(), 0);
    messages.receive(2, "d");
    await tester.pumpAndSettle();
    expect(badge(), 1);
  });
}
