import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/unread.dart';
import 'package:hazelnut_ui/theme.dart';

export 'package:hazelnut_logic/unread.dart';

class NotificationsReceivedIcon extends ConsumerWidget {
  final int chatId;
  const NotificationsReceivedIcon({super.key, required this.chatId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.read(appDependenciesProvider).prefsService.prefs;
    final messages = ref.watch(messageProviderProvider);

    final unread = unreadMessages(messages, prefs, chatId).length;
    if (unread == 0) return const SizedBox.shrink();

    final c = Theme.of(context).extension<CustomColors>()!;
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        color: c.accent.shade400,
      ),
      child: Text(
        "$unread",
        style: TextStyle(color: c.neutral.shade800, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}
