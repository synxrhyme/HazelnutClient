import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:sqflite_sqlcipher/sqflite.dart';

/// sqflite_sqlcipher hat keinen Windows-Teil. Dort läuft dieselbe SQLCipher-Bibliothek über FFI
/// (`hooks: user_defines` in app/pubspec.yaml), überall sonst bleibt es beim Plugin.
Future<Database> openDatabase(
  String path, {
  int? version,
  OnDatabaseCreateFn? onCreate,
  OnDatabaseVersionChangeFn? onUpgrade,
  String? password,
  bool singleInstance = true,
}) {
  if (!Platform.isWindows) {
    return cipher.openDatabase(path,
        version: version, onCreate: onCreate, onUpgrade: onUpgrade, password: password, singleInstance: singleInstance);
  }
  return databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(
    version: version,
    onCreate: onCreate,
    onUpgrade: onUpgrade,
    singleInstance: singleInstance,
    onConfigure: (db) async {
      if (password == null) return;
      // Normales SQLite ignoriert PRAGMA key stillschweigend und würde Klartext schreiben.
      if ((await db.rawQuery("PRAGMA cipher_version")).isEmpty) throw StateError("SQLCipher fehlt, Datenbank nicht geöffnet");
      await db.rawQuery('PRAGMA key = "$password"');
    },
  ));
}

Future<String> getDatabasesPath() async =>
    Platform.isWindows ? (await getApplicationSupportDirectory()).path : await cipher.getDatabasesPath();

Future<void> deleteDatabase(String path) =>
    Platform.isWindows ? databaseFactoryFfi.deleteDatabase(path) : cipher.deleteDatabase(path);
