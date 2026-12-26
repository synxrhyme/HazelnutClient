import 'package:flutter_test/flutter_test.dart';
import 'package:hazelnut_logic/frame_log.dart';

void main() {
  test("Geheimnisse werden auf jeder Ebene verdeckt, der Rest bleibt", () {
    expect(
      maskSecrets({
        "header": "auth_response",
        "authStatusCode": 0,
        "authToken": "t",
        "body": {
          "chatAuth": "p", "pushKey": "k", "deviceKey": "d", "deviceSignature": "s", "fcmToken": null, "text": "Hallo",
          "chats": [{"chatName": "A", "chatAuth": "q"}],
        },
      }),
      {
        "header": "auth_response",
        "authStatusCode": 0,
        "authToken": "•••",
        "body": {
          "chatAuth": "•••", "pushKey": "•••", "deviceKey": "•••", "deviceSignature": "•••", "fcmToken": null, "text": "Hallo",
          "chats": [{"chatName": "A", "chatAuth": "•••"}],
        },
      },
    );
  });

  test("behält nur die letzten Frames und keine riesigen Inhalte", () {
    final log = FrameLog();
    for (var i = 0; i <= FrameLog.maxFrames; i++) {
      log.add(sent: true, json: {"type": "ping", "n": i}, bytes: 15);
    }
    expect(log.frames, hasLength(FrameLog.maxFrames));
    expect((log.frames.first.body as Map)["n"], 1);
    log.add(sent: false, json: {"header": "sync_messages_response", "body": "x"}, bytes: 1000000);
    expect(log.frames.last.body, "Zu groß für die Anzeige");
  });
}
