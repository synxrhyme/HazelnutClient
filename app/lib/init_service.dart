import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut/deps.dart';
import 'package:hazelnut/local_notifications.dart';
import 'package:hazelnut/main.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/app_state_provider.dart';
import 'package:hazelnut_logic/auth_service.dart';
import 'package:hazelnut_logic/chat_provider.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/preferences_service.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import 'package:hazelnut_logic/server_message_handler.dart';
import 'package:hazelnut_logic/websocket_service.dart';
import 'package:hazelnut_shared/navigation.dart';
import 'package:hazelnut_ui/pages/main_page.dart';
import 'package:hazelnut_ui/pages/setup_page.dart';
import 'package:hazelnut_ui/snackbar_utils.dart';
import 'package:hazelnut_ui/theme.dart';
import 'package:hazelnut_ui/update_dialog.dart';

class InitService {
  static Future<void> initialize() async {
    final dependencies = await createDependencies(navigatorKey);
    final setupComplete = await dependencies.prefsService.getBool("setupComplete") ?? false;

    container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(dependencies),
        setupCompleteProvider.overrideWithValue(setupComplete),
        navigatorKeyProvider.overrideWithValue(navigatorKey),
      ],
    );

    container.read(authServiceProvider);
    // Nur Lokales abwarten, damit die Chatliste im ersten Bild vollständig ist
    final messageProvider = container.read(messageProviderProvider);
    await Future.wait([
      container.read(chatProviderProvider).loadChats(),
      messageProvider.loadAll(),
      messageProvider.loadUserId(dependencies.secureStorageService),
    ]);

    container.listen(chatProviderProvider, (_, chats) => publishChatShortcuts(chats.chats), fireImmediately: true);

    dependencies.webSocketBus.on('USER_SIGNED_OUT').listen((_) {
      if (!Platform.isWindows) FlutterLocalNotificationsPlugin().cancelAll(); // sie zeigen Nachrichten des alten Kontos
      container.updateOverrides([
        appDependenciesProvider.overrideWithValue(dependencies),
        setupCompleteProvider.overrideWithValue(false),
        navigatorKeyProvider.overrideWithValue(navigatorKey),
      ]);

      navigatorKey.currentState?.pushAndRemoveUntil(
        PageRouteBuilder(
          settings: RouteSettings(name: "setupPage"),
          pageBuilder: (context, animation, _) => SetupPage(),
          transitionsBuilder: (context, animation, _, child) {
            final slide = Tween<Offset>(begin: Offset(1, 0), end: Offset.zero)
                .animate(CurvedAnimation(parent: animation, curve: Curves.easeInOut));
            return SlideTransition(position: slide, child: child);
          },
        ),
        (route) => false,
      );
    });

    initWebSocketBusListeners(dependencies);

    // Netzwerk ohne await: offline oder bei schlechtem Netz hängt der Start sonst in den Timeouts
    unawaited(initFirebase());
    unawaited(initFullServices());

    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
    );

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    );

    FlutterNativeSplash.remove();
  }

  static Future<void> resetLocalData() async => DatabaseService.resetLocalData(
    secureStorage: SecureStorageService(),
    preferences: await PreferencesService.create(),
  );

  static void initWebSocketBusListeners(AppDependencies dependencies) {
    dependencies.webSocketBus.on('AUTHENTICATED').listen((_) => checkForUpdate(navigatorKey));
    dependencies.webSocketBus.on('VERSION_INCOMPATIBLE').listen((v) => showIncompatibleVersion(navigatorKey, v));

    dependencies.webSocketBus.on('REGISTERED').listen((_) => navigatorKey.currentState?.pushAndRemoveUntil(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 500),
        settings: const RouteSettings(name: "homePage"),
        pageBuilder: (context, animation, _) => const HomePage(),
        transitionsBuilder: (context, animation, _, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
              .animate(CurvedAnimation(parent: animation, curve: Curves.easeInOut)),
          child: child,
        ),
      ),
      (route) => false,
    ));
    dependencies.webSocketBus.on('CHATS_REMOVED').listen((_) => navigatorKey.currentState?.popUntil((route) => route.isFirst));
    dependencies.webSocketBus.on('CHAT_JOINED').listen((_) => navigatorKey.currentState?.pop()); // das Beitreten-Sheet

    dependencies.webSocketBus.on('SHOW_SNACKBAR').listen((payload) {
      final p = payload as Map<String, dynamic>;
      final ctx = rootScaffoldMessengerKey.currentContext;
        
      if (ctx == null || !ctx.mounted) return;
      final theme = Theme.of(ctx).extension<CustomColors>()!;
    
      Color? color1;
      Color? color2;
      IconData? icon;
      
      switch (p["severity"]) {
        case "error": {
          color1 = theme.error.shade500!;
          color2 = theme.error.shade400!;
          icon = Icons.error_outline_rounded;
        }
    
        case "warning": {
          color1 = theme.warning.shade500!;
          color2 = theme.warning.shade400!;
          icon = Icons.error_outline_rounded;
        }
    
        case "info": {
          color1 = theme.info.shade500!;
          color2 = theme.info.shade400!;
          icon = Icons.error_outline_rounded;
        }
    
        case "success": {
          color1 = theme.success.shade500!;
          color2 = theme.success.shade400!;
          icon = Icons.check_circle_outline_rounded;
        }
    
        default: {
          color1 = Colors.white;
          color2 = Colors.white;
          icon = Icons.question_mark_rounded;
        }
      }
    
      showAnimatedSnackbarGlobal(
        navigatorKey: navigatorKey,
        icon: icon,
        color1: color1,
        color2: color2,
        title: p["title"],
        heightOffset: 50,
      );
    });
  }
}

Future<void> initFirebase() async {
  if (Platform.isWindows) return; // FCM gibt es dort nicht
  try {
    await Firebase.initializeApp();
  } catch (e) {
    // Firebase.initializeApp() ist meist lokal und offline-tolerant, aber sicherheitshalber trotzdem abfangen
    return;
  }

  await ChatNotifications(container.read(appDependenciesProvider), container.read(messageProviderProvider)).init();

  await container.read(authServiceProvider).syncPush();
}

Future<void> initFullServices() async {
  final dependencies = container.read(appDependenciesProvider);
  final WebSocketService webSocketService = dependencies.webSocketService;
  //final ChatNotifications chatNotifications = dependencies.cga;

  //await ChatNotifications().init();

  webSocketService.setUrl("wss://hazelnut.synxrhyme.com/ws/");
  webSocketService.onMessage = (data) => handleServerMessage(container, data);
  await webSocketService.connect();
}