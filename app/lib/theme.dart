import 'dart:ui' show FontVariation;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Colours that change with light / dark mode. Read them with `context.rx`.
///
/// The identity stays "ink and paper": calm neutral chrome, a cream exam sheet
/// for anything that becomes a paper, and heat as the only strong colour —
/// always meaning "how often it was asked".
@immutable
class RXColors extends ThemeExtension<RXColors> {
  const RXColors({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.separator,
    required this.fg,
    required this.fg2,
    required this.fg3,
    required this.primary,
    required this.onPrimary,
    required this.tint,
    required this.paper,
    required this.paperInk,
    required this.paperSoft,
    required this.paperLine,
    required this.ok,
    required this.warn,
    required this.danger,
  });

  final Color bg, surface, raised, separator;
  final Color fg, fg2, fg3;
  final Color primary, onPrimary, tint;
  final Color paper, paperInk, paperSoft, paperLine;
  final Color ok, warn, danger;

  static const dark = RXColors(
    bg: Color(0xFF0A0D14),
    surface: Color(0xFF131824),
    raised: Color(0xFF1B2130),
    separator: Color(0x1FFFFFFF),
    fg: Color(0xFFF2F4F8),
    fg2: Color(0xFFA7B0C2),
    fg3: Color(0xFF6F798F),
    primary: Color(0xFFF4EFE4),
    onPrimary: Color(0xFF14161B),
    tint: Color(0xFFE6C98F),
    paper: Color(0xFFF4EFE4),
    paperInk: Color(0xFF1B1815),
    paperSoft: Color(0xFF6A635B),
    paperLine: Color(0xFFD9D0C0),
    ok: Color(0xFF7FC48F),
    warn: Color(0xFFE8A55E),
    danger: Color(0xFFEF6F5E),
  );

  static const light = RXColors(
    bg: Color(0xFFF3F1EC),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF7F5F0),
    separator: Color(0x14000000),
    fg: Color(0xFF15171C),
    fg2: Color(0xFF585F6E),
    fg3: Color(0xFF8D93A1),
    primary: Color(0xFF161A24),
    onPrimary: Color(0xFFFFFFFF),
    tint: Color(0xFF9A6A1F),
    paper: Color(0xFFFFFCF5),
    paperInk: Color(0xFF1B1815),
    paperSoft: Color(0xFF6A635B),
    paperLine: Color(0xFFE6DDCC),
    ok: Color(0xFF2E8B4E),
    warn: Color(0xFFB8670F),
    danger: Color(0xFFC8412F),
  );

  @override
  RXColors copyWith() => this;

  @override
  RXColors lerp(RXColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return RXColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      raised: l(raised, other.raised),
      separator: l(separator, other.separator),
      fg: l(fg, other.fg),
      fg2: l(fg2, other.fg2),
      fg3: l(fg3, other.fg3),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      tint: l(tint, other.tint),
      paper: l(paper, other.paper),
      paperInk: l(paperInk, other.paperInk),
      paperSoft: l(paperSoft, other.paperSoft),
      paperLine: l(paperLine, other.paperLine),
      ok: l(ok, other.ok),
      warn: l(warn, other.warn),
      danger: l(danger, other.danger),
    );
  }
}

extension RXContext on BuildContext {
  RXColors get rx => Theme.of(this).extension<RXColors>()!;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

/// Motion: short, decelerating, never bouncy on content.
abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 420);

  /// iOS-like ease-out.
  static const curve = Cubic(0.2, 0.8, 0.2, 1.0);
  static const emphasized = Cubic(0.05, 0.7, 0.1, 1.0);
}

abstract final class RX {
  /// 1× grey · 2× mauve · 3× amber · 4× orange · 5×+ coral.
  static Color heat(int count) => switch (count) {
        <= 1 => const Color(0xFF7A8296),
        2 => const Color(0xFF9A8FA8),
        3 => const Color(0xFFD29A4E),
        4 => const Color(0xFFE07A3E),
        _ => const Color(0xFFE65A44),
      };

  /// Newsreader (bundled, variable): headings and anything printed on a paper.
  static TextStyle serif(double size, {double weight = 500, Color? color, double height = 1.15}) => TextStyle(
        fontFamily: 'Newsreader',
        fontSize: size,
        height: height,
        color: color,
        letterSpacing: size >= 26 ? -0.4 : 0,
        fontVariations: [FontVariation('wght', weight), FontVariation('opsz', size.clamp(6, 72).toDouble())],
      );

  static const radius = 18.0;

  static ShapeBorder shape({double r = radius, Color? side}) => RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(r),
        side: side == null ? BorderSide.none : BorderSide(color: side, width: 0.8),
      );

  static ThemeData theme(Brightness brightness) {
    final c = brightness == Brightness.dark ? RXColors.dark : RXColors.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.tint,
      onSecondary: c.onPrimary,
      error: c.danger,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.fg,
      surfaceContainerHighest: c.raised,
      outline: c.separator,
      outlineVariant: c.separator,
    );
    final base = ThemeData(useMaterial3: true, brightness: brightness, colorScheme: scheme);
    return base.copyWith(
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      extensions: [c],
      // iOS feel everywhere: swipe-back pages, no ink ripples.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      textTheme: base.textTheme.apply(bodyColor: c.fg, displayColor: c.fg),
      dividerTheme: DividerThemeData(color: c.separator, thickness: 0.6, space: 0.6),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.fg),
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: c.tint,
        scaffoldBackgroundColor: c.bg,
        barBackgroundColor: c.bg.withValues(alpha: 0.78),
        textTheme: CupertinoTextThemeData(
          primaryColor: c.tint,
          navLargeTitleTextStyle: serif(34, weight: 560, color: c.fg),
          navTitleTextStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.fg, letterSpacing: -0.4),
          navActionTextStyle: TextStyle(fontSize: 17, color: c.tint, letterSpacing: -0.4),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        showDragHandle: true,
        dragHandleColor: c.fg3.withValues(alpha: 0.5),
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.fg,
        contentTextStyle: TextStyle(color: c.bg, fontSize: 14.5),
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.raised,
        hintStyle: TextStyle(color: c.fg3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.tint, width: 1.2),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.tint, selectionHandleColor: c.tint),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.tint, linearTrackColor: c.raised),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.ok : c.raised),
      ),
    );
  }
}
