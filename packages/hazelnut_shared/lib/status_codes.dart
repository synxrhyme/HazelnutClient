// ignore_for_file: constant_identifier_names

/// Einheitliche Status-Codes für ALLE Server-Antworten (Feld `statusCode`).
/// Jede Bedeutung hat genau eine Zahl — unabhängig davon, welche Aktion beantwortet wird.
/// Gegenstück im Server: schemes/StatusCodes.js (muss identisch sein).
/// Zahlen sind Wire-Format: nur ergänzen, nie umnummerieren.
class StatusCodes {
  static const int SUCCESS = 0;

  // Auth (Login, Refresh, Auth pro Nachricht)
  static const int AUTH_USER_NOT_FOUND = 1;
  static const int AUTH_TOKEN_INVALID = 2;
  static const int AUTH_TOKEN_EXPIRED = 3;

  static const int UNKNOWN_ERROR = 4;

  // Registrierung
  static const int USERNAME_TAKEN = 5;
  static const int APP_ALREADY_REGISTERED = 6;
  static const int FCM_TOKEN_MISSING = 7;

  // handshake_response: Hauptversion von App und Server verschieden
  static const int VERSION_INCOMPATIBLE = 8;

  // create_chat
  static const int CHAT_ALREADY_EXISTS = 100;

  // join_chat
  static const int CHAT_NOT_FOUND = 200;
  static const int CHAT_WRONG_PASSWORD = 201;
  static const int CHAT_ALREADY_JOINED = 202;

  // new_message
  static const int MESSAGE_ID_TAKEN = 301;

  // fetch_history (CHAT_NOT_FOUND = 200 wird mitbenutzt)
  static const int NOT_CHAT_MEMBER = 400;

  /// Token-Probleme: per Refresh-Token einen neuen Auth-Token holen.
  static bool needsTokenRefresh(dynamic code) =>
      code == AUTH_TOKEN_EXPIRED || code == AUTH_TOKEN_INVALID;
}
