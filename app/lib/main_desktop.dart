import 'package:hazelnut/deps.dart';
import 'package:hazelnut_ui_desktop/hazelnut_ui_desktop.dart';

/// Einstieg für Windows, Linux und macOS. main.dart leitet hierher weiter.
Future<void> main(List<String> args) =>
    runHazelnutDesktop(args: args, createDependencies: createDependencies, serverUrl: serverUrl);
