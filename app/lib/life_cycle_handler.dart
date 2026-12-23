import 'package:flutter/material.dart';
import 'package:hazelnut/main.dart';
import 'package:hazelnut_logic/message_provider.dart';

class MyAppLifecycleHandler extends StatefulWidget {
  final Widget child;
  const MyAppLifecycleHandler({super.key, required this.child});

  @override
  State<MyAppLifecycleHandler> createState() => _MyAppLifecycleHandlerState();
}

class _MyAppLifecycleHandlerState extends State<MyAppLifecycleHandler> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Nachrichten anzeigen, die der Hintergrund-Isolate aus Pushes gespeichert hat
    if (state == AppLifecycleState.resumed) container.read(messageProviderProvider).loadAll();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
