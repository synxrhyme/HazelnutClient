import 'package:flutter/material.dart';
import 'package:hazelnut_shared/theme.dart';

const monoFont = TextStyle(fontFamily: 'JetBrains Mono', fontFamilyFallback: ['Consolas', 'monospace'], fontSize: 12);

/// Farben des Desktop-Entwurfs „Nebel Stein“. Was das gemeinsame Theme schon hat, kommt von dort.
class Palette {
  Palette._(this._c, this.dark);

  factory Palette.of(BuildContext context) {
    final theme = Theme.of(context);
    return Palette._(theme.extension<CustomColors>()!, theme.brightness == Brightness.dark);
  }

  final CustomColors _c;
  final bool dark;

  Color get bg => _c.neutral.shade800!;
  Color get card => _c.neutral.shade600!;
  Color get field => _c.neutral.shade500!;
  Color get line => _c.neutral.shade300!;
  Color get strong => _c.neutral.shade200!;
  Color get text => _c.text!;
  Color get muted => _c.muted!;
  Color get accent => _c.accent.shade500!;
  Color get onAccent => _c.onAccent!;
  Color get green => _c.accent.shade400!;
  Color get error => dark ? _c.error.shade400! : _c.error.shade500!;
  Color get warning => _c.warning.shade500!;

  Color get side => dark ? const Color(0xFF161413) : const Color(0xFFF5F4F2);
  Color get chip => dark ? const Color(0xFF2A2725) : const Color(0xFFE9E7E4);
  Color get hover => dark ? const Color(0xFF211F1D) : const Color(0xFFECEAE7);

  /// Gelesen-Haken auf der eigenen Blase, die im Dark Mode hell ist: das Grün des anderen Modus.
  Color get read => dark ? const Color(0xFF3D8C1E) : const Color(0xFF6CD23A);
  Color get scrim => dark ? const Color(0x99000000) : const Color(0x591C1917);
}

ThemeData desktopTheme(ThemeData base) {
  final c = base.extension<CustomColors>()!;
  final hover = base.brightness == Brightness.dark ? const Color(0xFF211F1D) : const Color(0xFFECEAE7);
  RoundedRectangleBorder shape(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
  const label = TextStyle(fontFamily: 'Manrope', fontSize: 14, fontWeight: FontWeight.w600);

  return base.copyWith(
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: NoSplash.splashFactory,
    hoverColor: hover,
    focusColor: c.neutral.shade400,
    dividerTheme: DividerThemeData(color: c.neutral.shade300, thickness: 1, space: 1),
    popupMenuTheme: PopupMenuThemeData(
      color: c.neutral.shade600,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      menuPadding: const EdgeInsets.all(6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.neutral.shade300!),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.neutral.shade600,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.neutral.shade300!),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: c.accent.shade500,
        foregroundColor: c.onAccent,
        disabledBackgroundColor: c.neutral.shade400,
        disabledForegroundColor: c.muted,
        elevation: 0,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: shape(12),
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: shape(12),
        textStyle: label,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.text,
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(32),
        padding: EdgeInsets.zero,
        iconSize: 20,
        hoverColor: hover,
        shape: shape(10),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(color: c.accent.shade500, borderRadius: BorderRadius.circular(8)),
      textStyle: TextStyle(fontFamily: 'Manrope', fontSize: 12, color: c.onAccent),
    ),
    switchTheme: base.switchTheme.copyWith(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent.shade400 : c.neutral.shade200,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(c.neutral.shade200),
    ),
  );
}
