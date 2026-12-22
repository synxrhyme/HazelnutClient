import "package:flutter/material.dart";

// ─────────────────────────────────────────────────────────────────────────────
// CustomShade
//
// Nullable Shades erlauben Color.lerp bei Theme-Animationen.
// Neutral ist nach Rolle benannt, nicht nach Helligkeit: shade800 = Hintergrund,
// shade700/600/500 = Flächen (layer 1–3), shade400/300/200 = Rahmen/Avatare.
// Im Light Mode ist shade800 deshalb der hellste Ton.
// ─────────────────────────────────────────────────────────────────────────────

@immutable
class CustomShade {
  const CustomShade({
    this.shade200,
    this.shade300,
    this.shade400,
    this.shade500,
    this.shade600,
    this.shade700,
    this.shade800,
    this.selected,
    this.unselected,
    this.background,
  });

  final Color? shade200;
  final Color? shade300;
  final Color? shade400;
  final Color? shade500;
  final Color? shade600;
  final Color? shade700;
  final Color? shade800;

  final Color? selected;
  final Color? unselected;
  final Color? background;
}

// ─────────────────────────────────────────────────────────────────────────────
// CustomColors – ThemeExtension
//
// Zugriff im Widget:
//   final c = Theme.of(context).extension<CustomColors>()!;
//   c.accent.shade500   // Hauptakzent (Nebel Stein: fast schwarz / hell im Dark Mode)
//   c.neutral.shade300  // Hintergrundton
// ─────────────────────────────────────────────────────────────────────────────

class CustomColors extends ThemeExtension<CustomColors> {
  const CustomColors({
    required this.accent,
    required this.neutral,
    required this.error,
    required this.warning,
    required this.success,
    required this.info,
    required this.navbar,
    required this.basicChatColor,
    required this.basicProfileColor,
    required this.profileColors,
    required this.text,
    required this.muted,
    required this.onAccent,
  });

  // Haselnuss-Grün – der einzige Farbakzent
  final CustomShade accent;

  // Grautöne für alle UI-Flächen, Rahmen, Texte
  final CustomShade neutral;

  // Semantische Farben
  final CustomShade error;
  final CustomShade warning;
  final CustomShade success;
  final CustomShade info;

  // Navbar
  final CustomShade navbar;

  // Chat- und Profilakzente
  final Color? basicChatColor;
  final Color? basicProfileColor;
  final List<Color>? profileColors;

  // Vordergrund (Text/Icons) auf neutralen Flächen
  final Color? text;

  // Gedämpfter Text (Zeitstempel, Vorschau, Labels) und Vordergrund auf accent.shade500
  final Color? muted;
  final Color? onAccent;

  @override
  CustomColors copyWith({
    CustomShade? accent,
    CustomShade? neutral,
    CustomShade? error,
    CustomShade? warning,
    CustomShade? success,
    CustomShade? info,
    CustomShade? navbar,
    Color? basicChatColor,
    Color? basicProfileColor,
    List<Color>? profileColors,
    Color? text,
    Color? muted,
    Color? onAccent,
  }) {
    return CustomColors(
      accent:            accent            ?? this.accent,
      neutral:           neutral           ?? this.neutral,
      error:             error             ?? this.error,
      warning:           warning           ?? this.warning,
      success:           success           ?? this.success,
      info:              info              ?? this.info,
      navbar:            navbar            ?? this.navbar,
      basicChatColor:    basicChatColor    ?? this.basicChatColor,
      basicProfileColor: basicProfileColor ?? this.basicProfileColor,
      profileColors:     profileColors     ?? this.profileColors,
      text:              text              ?? this.text,
      muted:             muted             ?? this.muted,
      onAccent:          onAccent          ?? this.onAccent,
    );
  }

  @override
  CustomColors lerp(ThemeExtension<CustomColors>? other, double t) {
    if (other is! CustomColors) return this;
    return t < 0.5 ? this : other;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Palette
//
// Alle Rohwerte hier – nie direkt in Widgets verwenden.
// ─────────────────────────────────────────────────────────────────────────────

// Nebel Stein: warmes Steingrau, Flächen-Akzent = Textfarbe (eigene Nachrichten, Buttons).
// shade400 = Hazelnut-Grün der Website (hazelnut.synxrhyme.com), nur für kleine Akzente
// (aktiver Tab, Badges, Schalter, Cursor, Setup-Punkte). Rollen wie bei neutral: 400 = Text-/Icon-Akzent, 500 = Flächen-Akzent.
const _accentLight = CustomShade(
  shade200: Color(0xFFEFEDEA),
  shade300: Color(0xFFD6D3D1),
  shade400: Color(0xFF3D8C1E), // etwas dunkler als #4CAA26, damit es auf Hell lesbar bleibt
  shade500: Color(0xFF1C1917),
  shade600: Color(0xFF292524),
  shade700: Color(0xFF44403C),
  shade800: Color(0xFF0C0A09),
);

const _accentDark = CustomShade(
  shade200: Color(0xFF2A2725),
  shade300: Color(0xFF44403C),
  shade400: Color(0xFF6CD23A),
  shade500: Color(0xFFF5F5F4),
  shade600: Color(0xFFE7E5E4),
  shade700: Color(0xFFD6D3D1),
  shade800: Color(0xFFFAFAF9),
);

// neutral ist nach Rolle benannt: 800 = Hintergrund, 700 = Leisten, 600 = Karten/Sheets,
// 500 = Eingabefelder/fremde Nachrichten, 400 = Chips/Avatare, 300 = Linien, 200 = kräftige Rahmen.
const _neutralLight = CustomShade(
  shade200: Color(0xFFD6D3D1),
  shade300: Color(0xFFE7E5E4),
  shade400: Color(0xFFEFEDEA),
  shade500: Color(0xFFF2F1EF),
  shade600: Color(0xFFFFFFFF),
  shade700: Color(0xFFFAFAF9),
  shade800: Color(0xFFFAFAF9),
);

const _neutralDark = CustomShade(
  shade200: Color(0xFF3A3633),
  shade300: Color(0xFF262321),
  shade400: Color(0xFF2A2725),
  shade500: Color(0xFF1E1C1A),
  shade600: Color(0xFF1A1817),
  shade700: Color(0xFF121110),
  shade800: Color(0xFF121110),
);

const _error = CustomShade(
  shade200: Color(0xFFFFD6D6),
  shade300: Color(0xFFF5A0A0),
  shade400: Color(0xFFE86060),
  shade500: Color(0xFFCC2929),
  shade600: Color(0xFFA31616),
  shade700: Color(0xFF7A0A0A),
  shade800: Color(0xFF4D0000),
);

const _warning = CustomShade(
  shade200: Color(0xFFFFEABF),
  shade300: Color(0xFFFFCA70),
  shade400: Color(0xFFEFA030),
  shade500: Color(0xFFD07808),
  shade600: Color(0xFFA85E04),
  shade700: Color(0xFF804602),
  shade800: Color(0xFF562E01),
);

const _info = CustomShade(
  shade200: Color(0xFFD6E8FF),
  shade300: Color(0xFF96BFEF),
  shade400: Color(0xFF5593DA),
  shade500: Color(0xFF2E6DB8),
  shade600: Color(0xFF1F5290),
  shade700: Color(0xFF143A6B),
  shade800: Color(0xFF0A2244),
);

const _success = CustomShade(
  shade200: Color(0xFFD4F5D4),
  shade300: Color(0xFF97DF97),
  shade400: Color(0xFF58C458),
  shade500: Color(0xFF2E9E2E),
  shade600: Color(0xFF1F7A1F),
  shade700: Color(0xFF135A13),
  shade800: Color(0xFF083808),
);

// Avatar-Töne: gedämpft, werden mit niedriger Deckkraft als Fläche genutzt
const List<Color> _profileColors = [
  Color(0xFFC98B6B),
  Color(0xFF7C9BB5),
  Color(0xFF9A8BC0),
  Color(0xFF7FA88E),
  Color(0xFFC2A15E),
  Color(0xFFB57C8E),
  Color(0xFF6FA3A3),
  Color(0xFFA38F6F),
];

const _font = 'Manrope';

ThemeData _build({
  required Brightness brightness,
  required CustomShade accent,
  required CustomShade neutral,
  required Color text,
  required Color muted,
  required Color onAccent,
}) {
  final bg = neutral.shade800!;
  final card = neutral.shade600!;
  final field = neutral.shade500!;
  final chip = neutral.shade400!;
  final line = neutral.shade300!;
  final strong = neutral.shade200!;
  final acc = accent.shade500!;
  final green = accent.shade400!;

  TextStyle t(double size, FontWeight w, Color c, [double ls = 0]) =>
      TextStyle(fontFamily: _font, fontSize: size, fontWeight: w, color: c, letterSpacing: ls);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: _font,
    scaffoldBackgroundColor: bg,
    highlightColor: Colors.transparent,
    splashColor: text.withAlpha(10),
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: acc,
      onPrimary: onAccent,
      primaryContainer: chip,
      onPrimaryContainer: text,
      secondary: acc,
      onSecondary: onAccent,
      surface: bg,
      onSurface: text,
      surfaceContainerHighest: field,
      onSurfaceVariant: muted,
      outline: strong,
      outlineVariant: line,
      error: _error.shade500!,
      onError: Colors.white,
    ),
    extensions: [
      CustomColors(
        accent: accent,
        neutral: neutral,
        error: _error,
        warning: _warning,
        info: _info,
        success: _success,
        navbar: CustomShade(selected: accent.shade400, unselected: muted, background: bg),
        basicChatColor: acc,
        basicProfileColor: acc,
        profileColors: _profileColors,
        text: text,
        muted: muted,
        onAccent: onAccent,
      ),
    ],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: t(17, FontWeight.w600, text),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
    dialogTheme: DialogThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: line)),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: text, width: 1.2)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _error.shade500!)),
      hintStyle: TextStyle(color: muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: green, selectionHandleColor: green, selectionColor: green.withAlpha(60)),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: acc,
        foregroundColor: onAccent,
        disabledBackgroundColor: chip,
        disabledForegroundColor: muted,
        elevation: 0,
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: t(15, FontWeight.w600, onAccent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        side: BorderSide(color: line),
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: t(15, FontWeight.w600, text),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: text, textStyle: t(15, FontWeight.w600, text)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? bg : muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? green : chip),
      trackOutlineColor: WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: text),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 60,
      indicatorColor: chip,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? green : muted)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => t(12, s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500, s.contains(WidgetState.selected) ? text : muted)),
    ),
    iconTheme: IconThemeData(color: text, size: 22),
    listTileTheme: ListTileThemeData(
      tileColor: Colors.transparent,
      iconColor: muted,
      textColor: text,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    ),
    textTheme: TextTheme(
      headlineLarge: t(26, FontWeight.w600, text, -0.3),
      headlineMedium: t(21, FontWeight.w600, text),
      headlineSmall: t(17, FontWeight.w600, text),
      titleLarge: t(16, FontWeight.w600, text),
      titleMedium: t(15, FontWeight.w600, text),
      titleSmall: t(13, FontWeight.w600, text),
      bodyLarge: t(15, FontWeight.w400, text),
      bodyMedium: t(14, FontWeight.w400, text),
      bodySmall: t(12, FontWeight.w400, muted),
      labelLarge: t(14, FontWeight.w600, text),
      labelMedium: t(12, FontWeight.w500, muted),
      labelSmall: t(11, FontWeight.w500, muted),
    ),
  );
}

final ThemeData lightMode = _build(
  brightness: Brightness.light,
  accent: _accentLight,
  neutral: _neutralLight,
  text: const Color(0xFF1C1917),
  muted: const Color(0xFF57534E),
  onAccent: const Color(0xFFFAFAF9),
);

final ThemeData darkMode = _build(
  brightness: Brightness.dark,
  accent: _accentDark,
  neutral: _neutralDark,
  text: const Color(0xFFF5F5F4),
  muted: const Color(0xFFA8A29E),
  onAccent: const Color(0xFF121110),
);
