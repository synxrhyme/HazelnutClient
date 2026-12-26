import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/version_check.dart';

void main() {
  test("nur eine höhere Version gilt als neuer", () {
    expect(isNewerVersion("1.0.2", "1.0.1"), isTrue);
    expect(isNewerVersion("1.0.10", "1.0.9"), isTrue);
    expect(isNewerVersion("2.0.0", "1.9.9"), isTrue);
    expect(isNewerVersion("1.0.1", "1.0.1"), isFalse);
    expect(isNewerVersion("1.0.1", "1.1.0"), isFalse);
    expect(() => isNewerVersion("kaputt", "1.0.1"), throwsFormatException);
  });
}
