import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/loading_provider.dart';

void main() {
  testWidgets("Loader endet nach 10 s mit onTimeout, nach einer Antwort nicht", (tester) async {
    var timeouts = 0;
    final loader = LoadingService(onTimeout: () => timeouts++);

    loader.show();
    await tester.pump(const Duration(seconds: 9));
    expect(loader.isLoading, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(loader.isLoading, isFalse);
    expect(timeouts, 1);

    loader.show();
    loader.hide();
    await tester.pump(const Duration(seconds: 20));
    expect(timeouts, 1);
  });
}
