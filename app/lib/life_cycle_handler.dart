import 'package:flutter/material.dart';
import 'package:hazelnut_ui/components/notification_icon.dart';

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
    // Zählerstände aus dem Hintergrund-Isolate anzeigen
    if (state == AppLifecycleState.resumed) rebuildNotificationNumberTrigger.value++;
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
