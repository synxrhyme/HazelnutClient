import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/util.dart';

void main() {
  test("sanitizeRawInput lässt Sonderzeichen und Links unverändert", () {
    const text = "https://a.de/b?c=1&d=2 <3 \"x\" 'y'";
    expect(sanitizeRawInput("  $text\x00 "), text);
  });
}
