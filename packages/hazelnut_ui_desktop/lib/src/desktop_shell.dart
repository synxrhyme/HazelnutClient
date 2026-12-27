import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Was der Autostart mitgibt: Hazelnut bleibt dann im Infobereich.
const hiddenArgument = "--hidden";

const _assets = "packages/hazelnut_ui_desktop/assets/";

class DesktopPreferences {
  DesktopPreferences(this._prefs);

  final SharedPreferences _prefs;

  bool get notify => _prefs.getBool("desktopNotify") ?? true;
  bool get preview => _prefs.getBool("desktopPreview") ?? true;
  bool get keepRunning => _prefs.getBool("desktopKeepRunning") ?? true;

  Future<void> setNotify(bool value) => _prefs.setBool("desktopNotify", value);
  Future<void> setPreview(bool value) => _prefs.setBool("desktopPreview", value);
  Future<void> setKeepRunning(bool value) => _prefs.setBool("desktopKeepRunning", value);

  Size get windowSize => Size(_prefs.getDouble("windowWidth") ?? 1280, _prefs.getDouble("windowHeight") ?? 800);
  bool get windowMaximized => _prefs.getBool("windowMaximized") ?? false;

  Future<void> saveWindow({Size? size, required bool maximized}) async {
    await _prefs.setBool("windowMaximized", maximized);
    if (size == null) return;
    await _prefs.setDouble("windowWidth", size.width);
    await _prefs.setDouble("windowHeight", size.height);
  }
}

/// Verbindung zum Betriebssystem: Fenster, Infobereich, Meldungen, Autostart.
class DesktopShell extends ChangeNotifier with WindowListener, TrayListener {
  DesktopShell(this.preferences);

  final DesktopPreferences preferences;

  /// Klick auf eine Meldung.
  void Function(int chatId)? onOpenChat;

  /// Letzte Schritte vor dem Beenden. Dauern sie zu lange, endet das Programm trotzdem.
  Future<void> Function()? onQuit;

  static const _taskbar = MethodChannel("hazelnut/taskbar");

  final _notifications = FlutterLocalNotificationsPlugin();
  bool _trayReady = false;
  bool _notificationsReady = false;

  Future<void> init({required bool hidden}) async {
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    await windowManager.waitUntilReadyToShow(WindowOptions(
      title: "Hazelnut",
      size: preferences.windowSize,
      minimumSize: const Size(480, 560),
      center: true,
    ));
    await windowManager.setPreventClose(true);

    await _initTray();
    unawaited(_initNotifications());
    launchAtStartup.setup(appName: "Hazelnut", appPath: Platform.resolvedExecutable, args: [hiddenArgument]);

    // Ohne Symbol käme man an ein verstecktes Fenster nicht mehr heran
    if (hidden && _trayReady) return;
    if (preferences.windowMaximized) await windowManager.maximize();
    await showWindow();
  }

  Future<void> _initTray() async {
    try {
      if (Platform.isWindows) {
        _taskbar.setMethodCallHandler((call) => _setWindowsTrayIcon(light: call.arguments as bool));
        await _setWindowsTrayIcon(light: await _taskbar.invokeMethod<bool>("isLight") ?? false);
      } else {
        await trayManager.setIcon("${_assets}tray.png");
      }
      if (!Platform.isLinux) await trayManager.setToolTip("Hazelnut");
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: "open", label: "Hazelnut öffnen"),
        MenuItem.separator(),
        MenuItem(key: "quit", label: "Beenden"),
      ]));
      trayManager.addListener(this);
      _trayReady = true;
    } catch (e) {
      debugPrint("[Desktop] Kein Symbol im Infobereich: $e");
    }
  }

  Future<void> _setWindowsTrayIcon({required bool light}) =>
      trayManager.setIcon("${_assets}tray${light ? "_black" : ""}.ico");

  Future<void> _initNotifications() async {
    try {
      await _notifications.initialize(
        InitializationSettings(
          windows: WindowsInitializationSettings(
            appName: "Hazelnut",
            appUserModelId: "synxrhyme.Hazelnut",
            guid: "8a0c4a52-6f0e-4d0b-9c53-2f7b1f6f5e41",
            iconPath: File("${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/${_assets}notification.png").absolute.path.replaceAll("/", r"\"),
          ),
          linux: const LinuxInitializationSettings(defaultActionName: "Öffnen"),
          macOS: const DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (response) {
          final chatId = int.tryParse(response.payload ?? "");
          showWindow();
          if (chatId != null) onOpenChat?.call(chatId);
        },
      );
      _notificationsReady = true;
    } catch (e) {
      debugPrint("[Desktop] Meldungen nicht verfügbar: $e");
    }
  }

  Future<void> notify({required int chatId, required String title, required String body}) async {
    if (!_notificationsReady) return;
    try {
      await _notifications.show(
        chatId,
        title,
        body,
        const NotificationDetails(
          windows: WindowsNotificationDetails(),
          linux: LinuxNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
        payload: "$chatId",
      );
    } catch (e) {
      debugPrint("[Desktop] Meldung nicht angezeigt: $e");
    }
  }

  Future<void> showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  /// Ob man das Fenster gerade vor sich hat. Der Lifecycle von Flutter bleibt unter Windows
  /// auch bei verstecktem Fenster auf `resumed`.
  Future<bool> isInFront() async => await windowManager.isVisible() && await windowManager.isFocused();

  Future<bool> isAutostart() => launchAtStartup.isEnabled();
  Future<void> setAutostart(bool value) => value ? launchAtStartup.enable() : launchAtStartup.disable();

  Future<void> quit() async {
    await windowManager.setTitle(""); // ein neuer Start wartet dann, statt dieses Fenster zu holen
    await windowManager.hide();
    if (_trayReady) await trayManager.destroy();
    try {
      await onQuit?.call().timeout(const Duration(milliseconds: 800));
    } catch (e) {
      debugPrint("[Desktop] Beim Beenden: $e");
    }
    await windowManager.destroy();
  }

  @override
  void onWindowEvent(String eventName) {
    if (eventName == "focus" || eventName == "show") notifyListeners();
  }

  @override
  void onWindowClose() => _trayReady && preferences.keepRunning ? windowManager.hide() : quit();

  @override
  void onWindowResized() async => preferences.saveWindow(size: await windowManager.getSize(), maximized: false);
  @override
  void onWindowMaximize() => preferences.saveWindow(maximized: true);
  @override
  void onWindowUnmaximize() => preferences.saveWindow(maximized: false);

  @override
  void onTrayIconMouseDown() => showWindow();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem menuItem) => menuItem.key == "quit" ? quit() : showWindow();
}
