import 'package:flutter/material.dart';

import 'tokens.dart';

/// Substitutes for the design system's three proprietary voices.
///
/// CursorGothic, jjannon and berkeleyMono are not redistributable, so each role
/// gets the closest open face: Archivo for the gothic display, EB Garamond for
/// jjannon (both descend from Jean Jannon's old-style romans), JetBrains Mono
/// for the squared coding face. All three are bundled, so nothing is fetched at
/// runtime.
abstract final class DrFonts {
  static const display = 'Archivo';
  static const body = 'EBGaramond';
  static const mono = 'JetBrainsMono';
}

/// The design system's roles, reachable as `Theme.of(context).dr`.
@immutable
class DrTheme extends ThemeExtension<DrTheme> {
  const DrTheme({required this.colors, required this.text});

  final DrColors colors;
  final DrText text;

  @override
  DrTheme copyWith({DrColors? colors, DrText? text}) =>
      DrTheme(colors: colors ?? this.colors, text: text ?? this.text);

  /// Themes swap wholesale rather than blending, so the midpoint picks a side.
  @override
  DrTheme lerp(DrTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// The type hierarchy from DESIGN.md, expressed once.
///
/// The display face carries tracking that tightens as size grows (-0.03em at
/// 72px, relaxing to normal at 16px and below); that ratio is what makes the
/// gothic read as engineered rather than merely large.
@immutable
class DrText {
  const DrText._(this._fg, this._muted);

  factory DrText.of(DrColors c) => DrText._(c.fg, c.muted);

  final Color _fg;
  final Color _muted;

  TextStyle get hero => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.text4xl,
    height: DrScale.leadingTight,
    letterSpacing: DrScale.text4xl * DrScale.trackingDisplay,
    color: _fg,
  );

  TextStyle get section => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.text3xl,
    height: 1.2,
    letterSpacing: DrScale.text3xl * -0.02,
    color: _fg,
  );

  TextStyle get subhead => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.text2xl,
    height: 1.25,
    letterSpacing: DrScale.text2xl * -0.0125,
    color: _fg,
  );

  TextStyle get title => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.textXl,
    height: 1.3,
    letterSpacing: DrScale.textXl * -0.005,
    color: _fg,
  );

  TextStyle get bodySerif => TextStyle(
    fontFamily: DrFonts.body,
    fontSize: DrScale.textLg,
    height: DrScale.leadingBody,
    fontWeight: FontWeight.w500,
    color: _fg,
  );

  TextStyle get bodySans => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.textBase,
    height: DrScale.leadingBody,
    color: _fg,
  );

  TextStyle get label => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.textSm,
    height: 1.0,
    color: _fg,
  );

  TextStyle get caption => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.textXs,
    height: DrScale.leadingBody,
    color: _muted,
  );

  /// Uppercase micro label used for the instrument rail and section eyebrows.
  TextStyle get micro => TextStyle(
    fontFamily: DrFonts.display,
    fontSize: DrScale.textXs,
    height: 1.27,
    letterSpacing: 0.9,
    fontWeight: FontWeight.w600,
    color: _muted,
  );

  TextStyle get mono => TextStyle(
    fontFamily: DrFonts.mono,
    fontSize: 12.0,
    height: 1.4,
    color: _fg,
  );

  TextStyle get monoSmall => TextStyle(
    fontFamily: DrFonts.mono,
    fontSize: DrScale.textXs,
    height: 1.33,
    letterSpacing: -0.275,
    color: _fg,
  );
}

ThemeData _build(DrColors c, Brightness brightness) {
  final dr = DrTheme(colors: c, text: DrText.of(c));
  final t = dr.text;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.border,
    splashFactory: InkSparkle.splashFactory,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.accentOn,
      secondary: c.fg,
      onSecondary: c.bg,
      surface: c.surface,
      onSurface: c.fg,
      error: c.danger,
      onError: c.accentOn,
    ),
    textTheme: TextTheme(
      displayLarge: t.hero,
      headlineLarge: t.section,
      headlineMedium: t.subhead,
      titleLarge: t.title,
      bodyLarge: t.bodySerif,
      bodyMedium: t.bodySans,
      labelLarge: t.label,
      labelSmall: t.caption,
    ),
    iconTheme: IconThemeData(color: c.fg, size: 20),
    dividerTheme: DividerThemeData(color: c.border, space: 1, thickness: 1),
    // The system's focus signature is a diffused warm shadow, never a cold ring.
    focusColor: c.accent.withValues(alpha: 0.12),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.fg,
      contentTextStyle: t.bodySans.copyWith(color: c.bg),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DrScale.radiusSm),
      ),
    ),
    extensions: [dr],
  );
}

ThemeData drLightTheme() => _build(DrColors.light, Brightness.light);
ThemeData drDarkTheme() => _build(DrColors.dark, Brightness.dark);

extension DrThemeAccess on ThemeData {
  DrTheme get dr => extension<DrTheme>()!;
}

extension DrContext on BuildContext {
  DrTheme get dr => Theme.of(this).dr;
  DrColors get c => Theme.of(this).dr.colors;
  DrText get t => Theme.of(this).dr.text;
}
