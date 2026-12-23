import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:hazelnut_logic/app_dependencies.dart';

class LoadingService extends ChangeNotifier {
  LoadingService({this.onTimeout});

  static const Duration timeout = Duration(seconds: 10);

  final VoidCallback? onTimeout;
  Timer? _timer;
  bool _loading = false;

  bool get isLoading => _loading;

  void show() {
    _loading = true;
    _timer?.cancel();
    _timer = Timer(timeout, () {
      hide();
      onTimeout?.call();
    });
    notifyListeners();
  }

  void hide() {
    _timer?.cancel();
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final loadingServiceProvider = ChangeNotifierProvider<LoadingService>((ref) {
  return LoadingService(onTimeout: () {
    final deps = ref.read(appDependenciesProvider);
    deps.webSocketService.abandonRequest();
    deps.webSocketBus.emit("SHOW_SNACKBAR", {
      "severity": "error",
      "title": "Keine Antwort vom Server,\nbitte erneut versuchen",
    });
  });
});