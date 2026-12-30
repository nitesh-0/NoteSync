import 'package:material_ui/material_ui.dart';

/// Notion-inspired design tokens for LocalVault (100% offline, bundled Inter font).
@immutable
class NotionColors extends ThemeExtension<NotionColors> {
  final Color canvas;
  final Color sidebar;
  final Color surfaceHover;
  final Color surfaceSelected;
  final Color calloutBg;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color danger;
  final Color success;
  final Color iconMuted;

  const NotionColors({
    required this.canvas,
    required this.sidebar,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.calloutBg,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.danger,
    required this.success,
    required this.iconMuted,
  });

  static const NotionColors light = NotionColors(
    canvas: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF7F7F5),
    surfaceHover: Color(0xFFEFEFED),
    surfaceSelected: Color(0xFFE9E9E7),
    calloutBg: Color(0xFFF7F6F3),
    border: Color(0xFFECECEA),
    borderStrong: Color(0xFFDFDFDC),
    textPrimary: Color(0xFF37352F),
    textSecondary: Color(0xFF787774),
    textTertiary: Color(0xFFA9A8A5),
    accent: Color(0xFF2383E2),
    accentSoft: Color(0xFFE8F3FC),
    danger: Color(0xFFEB5757),
    success: Color(0xFF448361),
    iconMuted: Color(0xFF91918E),
  );

  static const NotionColors dark = NotionColors(
    canvas: Color(0xFF191919),
    sidebar: Color(0xFF202020),
    surfaceHover: Color(0xFF2C2C2C),
    surfaceSelected: Color(0xFF313131),
    calloutBg: Color(0xFF252525),
    border: Color(0xFF2F2F2F),
    borderStrong: Color(0xFF3D3D3D),
    textPrimary: Color(0xFFEBEBEA),
    textSecondary: Color(0xFF9B9A97),
    textTertiary: Color(0xFF6B6B68),
    accent: Color(0xFF529CCA),
    accentSoft: Color(0xFF1D3140),
    danger: Color(0xFFFF7369),
    success: Color(0xFF4DAB9A),
    iconMuted: Color(0xFF7F7F7D),
  );

  @override
  NotionColors copyWith({
    Color? canvas,
    Color? sidebar,
    Color? surfaceHover,
    Color? surfaceSelected,
    Color? calloutBg,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentSoft,
    Color? danger,
    Color? success,
    Color? iconMuted,
  }) {
    return NotionColors(
      canvas: canvas ?? this.canvas,
      sidebar: sidebar ?? this.sidebar,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceSelected: surfaceSelected ?? this.surfaceSelected,
      calloutBg: calloutBg ?? this.calloutBg,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      danger: danger ?? this.danger,
      success: success ?? this.success,
      iconMuted: iconMuted ?? this.iconMuted,
    );
  }

  @override
  NotionColors lerp(ThemeExtension<NotionColors>? other, double t) {
    if (other is! NotionColors) return this;
    return NotionColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceSelected: Color.lerp(surfaceSelected, other.surfaceSelected, t)!,
      calloutBg: Color.lerp(calloutBg, other.calloutBg, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
      iconMuted: Color.lerp(iconMuted, other.iconMuted, t)!,
    );
  }
}

extension NotionThemeContext on BuildContext {
  NotionColors get notion =>
      Theme.of(this).extension<NotionColors>() ?? NotionColors.light;
}

class NotionTheme {
  NotionTheme._();

  static const String fontFamily = 'Inter';

  static TextStyle inter({
    double size = 15,
    FontWeight weight = FontWeight.w400,
    double height = 1.55,
    double? letterSpacing,
    Color? color,
    TextDecoration? decoration,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      height: height,
      letterSpacing: letterSpacing,
      color: color,
      decoration: decoration,
    );
  }

  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final colors = isDark ? NotionColors.dark : NotionColors.light;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: Colors.white,
      primaryContainer: colors.accentSoft,
      onPrimaryContainer: colors.accent,
      secondary: colors.textSecondary,
      onSecondary: Colors.white,
      secondaryContainer: colors.surfaceHover,
      onSecondaryContainer: colors.textPrimary,
      tertiary: colors.textSecondary,
      onTertiary: Colors.white,
      error: colors.danger,
      onError: Colors.white,
      surface: colors.canvas,
      onSurface: colors.textPrimary,
      surfaceContainerLowest: colors.canvas,
      surfaceContainerLow: colors.sidebar,
      surfaceContainer: colors.calloutBg,
      surfaceContainerHigh: colors.surfaceHover,
      surfaceContainerHighest: colors.surfaceSelected,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.borderStrong,
      outlineVariant: colors.border,
    );

    final baseTextTheme = TextTheme(
      displaySmall: inter(size: 36, weight: FontWeight.w700, height: 1.2, letterSpacing: -0.7, color: colors.textPrimary),
      headlineMedium: inter(size: 26, weight: FontWeight.w700, height: 1.28, letterSpacing: -0.4, color: colors.textPrimary),
      headlineSmall: inter(size: 22, weight: FontWeight.w700, height: 1.3, letterSpacing: -0.3, color: colors.textPrimary),
      titleLarge: inter(size: 20, weight: FontWeight.w600, height: 1.35, letterSpacing: -0.2, color: colors.textPrimary),
      titleMedium: inter(size: 16, weight: FontWeight.w600, height: 1.4, color: colors.textPrimary),
      titleSmall: inter(size: 14, weight: FontWeight.w500, height: 1.35, color: colors.textPrimary),
      bodyLarge: inter(size: 15.5, weight: FontWeight.w400, height: 1.65, color: colors.textPrimary),
      bodyMedium: inter(size: 14, weight: FontWeight.w400, height: 1.45, color: colors.textPrimary),
      bodySmall: inter(size: 12.5, weight: FontWeight.w400, height: 1.4, color: colors.textSecondary),
      labelLarge: inter(size: 14, weight: FontWeight.w500, height: 1.25, color: colors.textPrimary),
      labelMedium: inter(size: 12.5, weight: FontWeight.w500, height: 1.25, color: colors.textSecondary),
      labelSmall: inter(size: 11, weight: FontWeight.w600, height: 1.2, letterSpacing: 0.4, color: colors.textSecondary),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      textTheme: baseTextTheme,
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: colors.textSecondary, size: 18),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? const Color(0xFF252525) : Colors.white,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colors.borderStrong),
        ),
        textStyle: inter(size: 13.5, color: colors.textPrimary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? const Color(0xFF252525) : Colors.white,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.borderStrong),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2F2F2F) : const Color(0xFF37352F),
        contentTextStyle: inter(size: 13.5, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(
          colors.textTertiary.withValues(alpha: 0.35),
        ),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(6),
      ),
      extensions: [colors],
    );
  }
}
