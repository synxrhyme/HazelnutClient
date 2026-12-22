import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/websocket_bus.dart';
import 'package:hazelnut_shared/models.dart';
import 'package:hazelnut_ui/components/message_widget.dart';
import 'package:hazelnut_ui/theme.dart';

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

class _Messages extends MessageProvider {
  _Messages() : super(_Storage(), _Db(), WebSocketBus());
  @override
  String? get userId => "ich";
}

Future<Icon?> _tick(WidgetTester tester, ThemeData theme, {String sender = "ich", int pending = 0, int status = 0}) async {
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [messageProviderProvider.overrideWith((ref) => _Messages())],
    child: MaterialApp(
      theme: theme,
      home: Scaffold(
        body: MessageWidget(
          message: MessageModel(
            messageId: "m", chatId: 0, text: "Hallo", senderId: sender, senderName: "X",
            sentTimestamp: "2026-12-22T10:00:00.000Z", receivedTimestamp: "", pending: pending, status: status),
        ),
      ),
    ),
  ));
  return tester.widgetList<Icon>(find.byType(Icon)).firstOrNull;
}

void main() {
  for (final (name, theme, green) in [
    ("hell", lightMode, const Color(0xFF6CD23A)),
    ("dunkel", darkMode, const Color(0xFF3D8C1E)),
  ]) {
    testWidgets("Haken je Status ($name)", (tester) async {
      expect((await _tick(tester, theme, pending: 1))!.icon, Icons.schedule_rounded);
      expect((await _tick(tester, theme))!.icon, Icons.check_rounded);

      final received = await _tick(tester, theme, status: 1);
      expect(received!.icon, Icons.done_all_rounded);
      expect(received.color, isNot(green));

      final read = await _tick(tester, theme, status: 2);
      expect(read!.icon, Icons.done_all_rounded);
      expect(read.color, green);

      expect(await _tick(tester, theme, sender: "andere", status: 2), isNull);
    });
  }
}
