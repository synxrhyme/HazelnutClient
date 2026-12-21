import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_ui/theme.dart';

final ValueNotifier<int> rebuildNotificationNumberTrigger = ValueNotifier(0);

class NotificationsReceivedIcon extends ConsumerStatefulWidget {
  final int chatId;
  const NotificationsReceivedIcon({super.key, required this.chatId});

  @override
  ConsumerState<NotificationsReceivedIcon> createState() => _NotificationsReceivedIconState();
}

class _NotificationsReceivedIconState extends ConsumerState<NotificationsReceivedIcon> {
  @override
  Widget build(BuildContext context) {
    final dependencies = ref.read(appDependenciesProvider);
    final PreferencesService prefs = dependencies.prefsService;
    ref.watch(messageProviderProvider); // neu laden, wenn Nachrichten dazukommen
    final String ownUserId = ref.read(authServiceProvider).userId ?? "";

    return ValueListenableBuilder(
      valueListenable: rebuildNotificationNumberTrigger,
      builder: (context, _, __) {
        return FutureBuilder(
          future: prefs.getString("read_${widget.chatId}").then((since) =>
              dependencies.databaseService.countUnread(widget.chatId, ownUserId, since ?? "")),
          builder: (context, asyncSnapshot) {
            while (asyncSnapshot.connectionState == ConnectionState.waiting) {
              return SizedBox(
                width: 30,
                height: 30,
              );
            }

            if (asyncSnapshot.data != null && asyncSnapshot.data != 0) {
              return Center(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(1000),
                    color: Theme.of(context).extension<CustomColors>()!.accent.shade500
                  ),
                  width: 27,
                  height: 27,
                  child: Center(
                    child: Text(
                      asyncSnapshot.data.toString(),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontFamily: "Space Grotesk"
                      ),
                    ),
                  ),
                ),
              );
            }

            else {
              return SizedBox.shrink();
            }
          }
        );
      }
    );
  }
}