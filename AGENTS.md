# AGENTS.md — Hazelnut Android (Client)

Flutter-Monorepo für den Hazelnut Messenger. Der Server liegt im Schwester-Repo
`../HazelnutServer` und wird in einer **anderen Session** bearbeitet.

## Schnellstart

Es gibt **kein Root-`pubspec.yaml`**. Alle Flutter-Befehle aus `app/` ausführen
(dort startet auch das VSCode-Terminal):

```powershell
cd app
flutter pub get
flutter analyze
flutter run
flutter build windows --release  # Desktop, braucht Visual Studio 2022
flutter build apk --release      # Release: app/build.bat (obfuscate + prod.config.json)
```

- Starten/Bauen immer mit `--dart-define-from-file=prod.config.json` (im Ordner `app/`),
  sonst ist die App-ID leer und der Handshake bricht mit einem `StateError` ab.
- Tests aus `app/` starten, auch die der Pakete: `flutter test ../packages/hazelnut_logic/test`. Nur `app` nutzt die
  Kopie `packages/mlkem_native`, die sich mit MSVC bauen lässt. Datenbanktests brauchen `sqlcipher.dll` im PATH
  (`app/build/windows/x64/runner/Release`), Servertests zusätzlich `--dart-define=ID=test-identifier`.
  `app/test/widget_test.dart` ist die kaputte Flutter-Vorlage.
- Kein CI, kein separates Lint-/Format-Script. `analysis_options.yaml` lockert
  `flutter_lints` (u. a. `avoid_print` aus).

## Setup & Secrets

- `app/prod.config.json` (gitignored) enthält `{"ID": "<App-ID>"}`. Wird per
  `--dart-define-from-file` als Compile-time-Konstante eingebaut
  (`String.fromEnvironment('ID')` in `websocket_handshake.dart`); der Handshake sendet
  deren SHA-256, der Wert muss exakt `process.env.ID` des Servers entsprechen.
  **Niemals committen oder in Notizen schreiben.** Keine `.env` und kein `flutter_dotenv` mehr.
- Die ID steckt trotzdem in der APK (`libapp.so`) und ist mit Aufwand extrahierbar —
  sie ist ein App-Kennzeichen, kein echtes Geheimnis.
- Firebase braucht `app/android/app/google-services.json` und
  `app/lib/firebase_options.dart`. Init-Fehler werden geschluckt → App startet,
  Push fehlt still.
- Android: `compileSdk 36`, Java 17, NDK `28.2.13676358`, ABIs `arm64-v8a` /
  `armeabi-v7a` / `x86_64`; Release wird mit dem Debug-Key signiert.
- Client-WebSocket: `wss://hazelnut.synxrhyme.com/ws/`
  (Server: HTTP 1001, WS 1002, MongoDB).

## Aufbau

```
app/                          Bootstrap/Entry, Firebase, OS-Integration
  lib/main.dart               App-Start, globale Keys (navigatorKey, container, ...)
  lib/init_service.dart       Dependency-Aufbau, Provider-Overrides, DB/Firebase/WS-Init
  lib/main_desktop.dart       Einstieg für Windows, Linux und macOS (main.dart leitet weiter)
packages/hazelnut_logic/      Services, Provider, WebSocket, Krypto, SQLCipher
packages/hazelnut_ui/         Oberfläche fürs Handy
packages/hazelnut_ui_desktop/ Oberfläche für den Computer, Fenster, Infobereich, Meldungen
packages/hazelnut_shared/     Models, StatusCodes, navigatorKeyProvider
```

Abhängigkeitsrichtung: `app` → `hazelnut_ui` oder `hazelnut_ui_desktop` → `hazelnut_logic` → `hazelnut_shared`.
Die beiden Oberflächen kennen sich nicht. Eingehende Nachrichten verarbeitet `hazelnut_logic/server_message_handler.dart`
und meldet sie der Oberfläche nur über den `WebSocketBus`.
`app` hängt zusätzlich direkt an allen Packages. Kein Publish nötig;
Änderungen in `packages/` wirken nach `flutter pub get` in `app/`.

## Dependency Injection (leicht zu übersehen)

- `appDependenciesProvider`, `setupCompleteProvider` und `navigatorKeyProvider` werfen
  absichtlich `UnimplementedError`. Sie werden **nur** in `app/lib/init_service.dart`
  per `ProviderContainer(overrides: ...)` gesetzt. In Packages nie eigene Instanzen
  erzeugen.
- `AppDependencies` bündelt SecureStorage, Prefs, DB, WebSocketService, WebSocketBus
  und LoadingService; `app/lib/deps.dart` baut sie zusammen.
- Interne Events laufen über `WebSocketBus` (Strings, broadcast): `AUTHENTICATE`,
  `AUTHENTICATED`, `DIS-AUTHENTICATE`, `REFRESH_TOKEN`, `REFRESH_TOKEN_FOR_ACTION`,
  `IVCRED_SIGNOUT`, `USER_SIGNED_OUT`, `SHOW_SNACKBAR`.
- UI-Theme: `Theme.of(context).extension<CustomColors>()!`; Konvention `shade200` =
  hellster, `shade800` = dunkelster Ton.

## WebSocket-Protokoll

- Phase 1 (Klartext): `key_exchange` → `key_exchange_response` → `key_confirmation`;
  danach Ping/Pong alle 15 s (Timeout 30 s). Krypto: ML-KEM-768 + Ed25519-Signaturen.
- Phase 2: alles als `{type:"enc", iv, data, tag}` (AES-256-GCM). Session-Key:
  HKDF-SHA256, Salt 32 Nullbytes, Info `mlkem768-hkdf-aes256gcm-v1`.
- `sendRaw()` = ohne Auth-Header (Handshake, `auth`, `auth_request`,
  `refresh_request`). `sendMessage()` = hängt `authToken` + `userId` an. Falsche
  Methode bricht Auth/Handshake. `new_message` geht immer aus `msg.db` raus
  (`_sendNextPending`): einzeln, die nächste erst nach `message_response`.
- Envelope `{header, body}`. Antworten nutzen `status` (Auth/Handshake) bzw.
  `statusCode` (App). In `onMessage` **zuerst** `authStatusCode` prüfen
  (Refresh/Signout + `return`), erst danach `statusCode` (siehe `TODO.md`).
- Client→Server: `auth`, `auth_request`, `refresh_request`, `create_chat`,
  `join_chat`, `new_message`, `received_message`, `read_message`, `sync_messages`.
- Server→Client: `handshake_response`, `auth_response`, `refresh_response`,
  `registration_response`, `chat_creation_response`, `join_response`,
  `message_response`, `broadcast_message`, `chat_member_joined`,
  `sync_messages_response`, `message_receipts`, `read_message_response`.
  Ein `received_message_response` gibt es **nicht**; auf `received_message` folgt
  serverseitig nur ein verschlüsseltes `null`.
- Message-IDs sind UUIDv7-Strings (Client `generateUniqueMessageId`, Server `uuidv7`);
  DB-Spalte ist `TEXT`. `DatabaseService.getLatestMessageId()` castet noch auf `int`
  → nicht verwenden.
- `packages/hazelnut_shared/lib/status_codes.dart` und
  `../HazelnutServer/schemes/StatusCodes.js` sind manuell synchron zu halten.

## Datenhaltung

- Verschlüsselt per SQLCipher, Schlüssel `dbKey` in SecureStorage. Vor jedem `openDatabase` mit
  `password` muss `_encryptIfPlaintext` laufen: Das Plugin kann Klartext-Dateien sonst löschen.
- Drei SQLCipher-DBs in `DatabaseService`: `chat.db` (`chats`, `chat_users`),
  `msg.db` (`messages`), `user.db` (`users`). Alle Version 1, nur `onCreate`,
  **kein `onUpgrade`** → Schemaänderungen brauchen Version-Bump + Migration.
- `pending = 1` heißt: lokal gespeichert, vom Server noch nicht bestätigt.
  `markMessageSent` setzt `0`.
- Keine Encryption-at-rest; `_preferences` ist nur als Platzhalter markiert.

## Server/Client-Grenze (Pflicht bei Feature-Arbeit)

- Server-Repo: `C:\Users\sasch\Desktop\hazelnut\HazelnutServer`
  (Node/Express/xstate/ws/Mongoose, Start `npm start`). Gehört einer anderen
  Session — nicht ungefragt ändern.
- Vault: `C:\Users\sasch\Desktop\dev vault\projects\` mit
  `hazelnut_android.md` (Client), `hazelnut_server.md` (Server) und
  `hazelnut-schnittstelle.md` (gemeinsame Schnittstelle).
- Bei Features, die beide Seiten betreffen: **in beiden** Seitennotizen den Abschnitt
  „Wie die andere Seite funktioniert“ aktualisieren **und** Header/Felder/Statuscodes/
  Auth in `hazelnut-schnittstelle.md` nachziehen; `_index.md` verlinken. Keine Secrets.
- Bei Interface-Änderungen (Endpunkt, Nachrichtenformat, Auth, Statuscodes) den User
  explizit darauf hinweisen, dass die Server-Session angepasst werden muss.

## Aktuelle Cross-Side-Inkonsistenzen

- **Handshake aktuell inkompatibel:** Der Server verifiziert Ed25519 mit `data.publicKey`
  (ML-KEM) statt `authPublicKey`, nutzt SHA-512 statt SHA-256 (ID und
  Key-Bestätigung) und liest im Guard `event.hash` statt
  `context.keyConfirmationMessage.hash`. Mit diesem Server-Checkout ist kein
  erfolgreicher Handshake möglich. Der Client verbindet fest gegen
  `wss://hazelnut.synxrhyme.com/ws/`; vor Debug-Vergleichen Deploy-Commit und
  Server-Log prüfen.
- `received_message`: Client sendet `messageId` auf Top-Level
  (`server_message_handler.dart`), Server liest `body.messageId` + `body.receiverId`
  (`machines/appMachine.js`) und ignoriert den Auth-Code. Auf Erfolg antwortet der
  Server mit verschlüsseltem `null`, nicht mit `received_message_response`; der
  Client-Case dafür ist tot. Vor Änderungen beide Seiten abgleichen.
- `message_response` / `MESSAGE_ID_TAKEN`: Server liefert `oldMessageId` /
  `newMessageId`; das Client-Handling ist auskommentiert.
- `sync_messages` wird vom Client nirgends gesendet; `sync_messages_response` ist
  ein leerer Case.
- Auth-Token läuft nach 30 min ab; der Client erneuert über `refresh_request`,
  unterschrieben mit dem Geräteschlüssel im Android-Keystore (`device_key_service.dart`).
