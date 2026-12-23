# Hazelnut

**Nachrichten, die unterwegs keiner mitliest.**

Hazelnut ist ein quelloffener Messenger für Android. Die Verbindung zwischen App und Server ist mit ML-KEM-768 und AES-256-GCM verschlüsselt, damit auch künftige Quantencomputer den Mitschnitt von heute nicht entschlüsseln können. Gegen EU-Chatkontrolle.

[Website](https://hazelnut.synxrhyme.com) · [Download](https://hazelnut.synxrhyme.com/download) · [Server-Repository](https://github.com/synxrhyme/HazelnutServer) · [Rechtliches](https://hazelnut.synxrhyme.com/legal)

Dieses Repository enthält die App, geschrieben in Flutter.

## Download

Die APK gibt es auf [hazelnut.synxrhyme.com/download](https://hazelnut.synxrhyme.com/download), sobald die erste Version veröffentlicht ist. Hazelnut ist noch in Entwicklung.

## Funktionen

- **Chaträume:** Du kannst beliebig viele anlegen. Jeder hat einen Namen und ein Passwort, öffentliche Räume gibt es nicht.
- **Echtzeit:** Nachrichten laufen über eine dauerhafte, verschlüsselte WebSocket-Verbindung.
- **Verschlüsselt auf dem Handy:** Deine Chats liegen lokal in einer verschlüsselten Datenbank (SQLCipher).
- **Konto am Gerät:** Die Anmeldung hängt an einem Schlüssel im Android-Keystore, der das Gerät nicht verlässt.
- **Push ohne Inhalt:** Benachrichtigungen laufen über Firebase und enthalten nicht den Text der Nachricht.

Mehr dazu steht auf der [Website](https://hazelnut.synxrhyme.com/#features).

## Sicherheit

Vor der ersten Nachricht handeln App und Server einen gemeinsamen Schlüssel aus:

1. Die App erzeugt für die Verbindung ein temporäres ML-KEM-768-Schlüsselpaar.
2. Der Server verpackt damit ein gemeinsames Geheimnis, das nur die App wieder öffnen kann.
3. Beide Seiten signieren ihren Teil mit Ed25519. Den öffentlichen Schlüssel des Servers kennt die App bereits und akzeptiert keinen anderen.
4. Danach wird jede Nachricht mit AES-256-GCM verschlüsselt und auf Veränderungen geprüft.

> **Was das heute nicht leistet:** Verschlüsselt ist der Weg zwischen App und Server, nicht der Weg von Person zu Person. Der Server kann Nachrichten lesen. Ende-zu-Ende-Verschlüsselung ist geplant, aber noch nicht eingebaut.

Der Ablauf ist auch auf der [Website](https://hazelnut.synxrhyme.com/#security) erklärt.

## Für später geplant

- **Ende-zu-Ende-Verschlüsselung:** Dann kann auch der Server Nachrichten nicht mehr lesen.
- **Eigener Server:** Du betreibst Hazelnut auf deiner Hardware und trägst die Adresse in der App ein.
- **Chaträume pro Server:** Die App verbindet sich mit mehreren Servern, jeder mit eigenen Räumen.
- **ML-DSA** soll Ed25519 bei den Signaturen ablösen.

Den aktuellen Stand zeigt der [Ausblick auf der Website](https://hazelnut.synxrhyme.com/#planned).

## Selbst bauen

Du brauchst Flutter mit Dart ab 3.8, Java 17 und das Android SDK 36 mit NDK 28.2.13676358.

Zwei Dateien fehlen absichtlich im Repository:

| Datei | Inhalt |
| --- | --- |
| `app/prod.config.json` | `{"ID": "<App-ID>"}`, muss der `ID` des Servers entsprechen |
| `app/android/app/google-services.json` | Konfiguration deines Firebase-Projekts für Push |

```sh
cd app
flutter pub get
flutter run --dart-define-from-file=prod.config.json
```

Ein signierter Release-Build braucht zusätzlich `app/android/key.properties` mit deinem Signaturschlüssel. `app/build.bat` baut ihn unter Windows.

Die App verbindet sich fest mit `hazelnut.synxrhyme.com`. Wer gegen einen eigenen Server entwickelt, ändert die Adresse in `app/lib/init_service.dart` und den öffentlichen Serverschlüssel in `packages/hazelnut_logic/lib/websocket_handshake.dart`.

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `app/` | Start der App, Firebase, Android-Anbindung |
| `packages/hazelnut_ui/` | Oberfläche und Theme |
| `packages/hazelnut_logic/` | Verbindung, Verschlüsselung, Datenbank |
| `packages/hazelnut_shared/` | Gemeinsame Modelle und Statuscodes |

## Lizenz

[MIT](LICENSE)
