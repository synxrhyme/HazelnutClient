import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/database_service.dart';

void main() {
  test('nur unverschlüsselte SQLite-Dateien gelten als Klartext', () async {
    final dir = await Directory.systemTemp.createTemp('hazelnut_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/msg.db');

    expect(await DatabaseService.isPlaintext(file), isFalse, reason: 'fehlt');
    await file.writeAsBytes([]);
    expect(await DatabaseService.isPlaintext(file), isFalse, reason: 'leer');
    await file.writeAsBytes(List.generate(4096, (i) => (i * 37) % 256));
    expect(await DatabaseService.isPlaintext(file), isFalse, reason: 'verschlüsselt');
    await file.writeAsBytes([...'SQLite format 3\u0000'.codeUnits, ...List.filled(4080, 1)]);
    expect(await DatabaseService.isPlaintext(file), isTrue);
  });
}
