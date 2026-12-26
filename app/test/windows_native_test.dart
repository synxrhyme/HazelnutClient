@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/database_service.dart';
import 'package:hazelnut_logic/encrypted_database.dart';
import 'package:mlkem_native/mlkem768.dart';

// Braucht sqlcipher.dll aus dem Windows-Build im PATH (build/windows/x64/runner/Release).
void main() {
  test('ML-KEM-768: beide Seiten erhalten dasselbe Geheimnis', () {
    final mlkem = MLKEM768();
    final pair = mlkem.generateKeyPair();
    final sent = mlkem.encapsulate(pair.publicKey);
    expect(mlkem.decapsulate(sent.ciphertext, pair.secretKey), sent.sharedSecret);
  });

  test('Datenbank ist verschlüsselt und öffnet nur mit dem richtigen Schlüssel', () async {
    final dir = await Directory.systemTemp.createTemp('hazelnut_db');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/test.db';
    String key(String digit) => "x'${digit * 64}'";

    final db = await openDatabase(path, password: key('a'), version: 1,
        onCreate: (db, _) => db.execute("CREATE TABLE t(v TEXT)"));
    await db.insert('t', {'v': 'geheim'});
    await db.close();
    expect(await DatabaseService.isPlaintext(File(path)), isFalse);
    expect(String.fromCharCodes(await File(path).readAsBytes()), isNot(contains('geheim')));

    await expectLater(openDatabase(path, password: key('b'), version: 1), throwsA(anything));
    final again = await openDatabase(path, password: key('a'), version: 1);
    expect((await again.query('t')).single['v'], 'geheim');
    await again.close();
  });
}
