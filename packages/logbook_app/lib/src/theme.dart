import 'package:material_ui/material_ui.dart';

/// The palette and shadows of the screen, "Calm Paper": warm paper in the
/// light theme, warm charcoal in the dark one, soft shadows instead of hard
/// borders, and a terracotta accent. Read it with [LogbookColors.of], so
/// that it follows the theme.
@immutable
class LogbookColors extends ThemeExtension<LogbookColors> {
  const LogbookColors({
    required this.background,
    required this.side,
    required this.card,
    required this.line,
    required this.text,
    required this.muted,
    required this.ink,
    required this.onInk,
    required this.bad,
    required this.badSoft,
    required this.accent,
    required this.chip,
    required this.hover,
    required this.shadow,
    required this.shadowStrong,
  });

  static const light = LogbookColors(
    background: Color(0xFFFBF8F2),
    side: Color(0xFFF4EFE6),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFEBE4D8),
    text: Color(0xFF2A2520),
    muted: Color(0xFF756C5F),
    ink: Color(0xFF2A2520),
    onInk: Color(0xFFFBF8F2),
    bad: Color(0xFFB93A2A),
    badSoft: Color(0xFFFDEEEA),
    accent: Color(0xFFA8472A),
    chip: Color(0xFFEFE8DC),
    hover: Color(0x0F2A2520),
    shadow: Color(0x1A46301A),
    shadowStrong: Color(0x612A2520),
  );

  static const dark = LogbookColors(
    background: Color(0xFF171411),
    side: Color(0xFF1D1916),
    card: Color(0xFF26211D),
    line: Color(0xFF363029),
    text: Color(0xFFF1EAE0),
    muted: Color(0xFFA3988B),
    ink: Color(0xFFF1EAE0),
    onInk: Color(0xFF1A1613),
    bad: Color(0xFFF2796A),
    badSoft: Color(0xFF3A211D),
    accent: Color(0xFFE8905F),
    chip: Color(0xFF332D26),
    hover: Color(0x12F1EAE0),
    shadow: Color(0x59000000),
    shadowStrong: Color(0x99000000),
  );

  /// The page behind everything.
  final Color background;

  /// The project list's side.
  final Color side;

  /// Cards and fields.
  final Color card;
  final Color line;
  final Color text;
  final Color muted;

  /// What stands out strongly: the running player, the line under a day.
  final Color ink;

  /// Text and icons on [ink].
  final Color onInk;

  /// Warnings and overruns, and the soft tint behind them.
  final Color bad;
  final Color badSoft;

  /// The one accent: links, the focus of a field, the short bar under a
  /// date, the hover of a quiet button.
  final Color accent;

  /// A small tinted label, such as the count of a group.
  final Color chip;

  /// What a hovered quiet control is tinted with.
  final Color hover;

  /// The color of the soft shadows, and of the stronger one under the
  /// player.
  final Color shadow;
  final Color shadowStrong;

  /// The shadow of a card of the project list: a hairline and a long, soft
  /// fall.
  List<BoxShadow> get cardShadow => [
    BoxShadow(color: shadow, blurRadius: 2, offset: const Offset(0, 1)),
    BoxShadow(
      color: shadow,
      blurRadius: 28,
      spreadRadius: -18,
      offset: const Offset(0, 14),
    ),
  ];

  /// The shadow of a time entry: lighter than [cardShadow].
  List<BoxShadow> get entryShadow => [
    BoxShadow(color: shadow, blurRadius: 2, offset: const Offset(0, 1)),
    BoxShadow(
      color: shadow,
      blurRadius: 22,
      spreadRadius: -16,
      offset: const Offset(0, 10),
    ),
  ];

  /// The shadow of a small pill: a field or a button.
  List<BoxShadow> get pillShadow => [
    BoxShadow(color: shadow, blurRadius: 2, offset: const Offset(0, 1)),
  ];

  /// The shadow of the player, which floats above the timeline.
  List<BoxShadow> get playerShadow => [
    BoxShadow(
      color: shadowStrong,
      blurRadius: 44,
      spreadRadius: -16,
      offset: const Offset(0, 22),
    ),
    BoxShadow(color: shadow, blurRadius: 6, offset: const Offset(0, 2)),
  ];

  static LogbookColors of(BuildContext context) =>
      Theme.of(context).extension<LogbookColors>()!;

  @override
  LogbookColors copyWith({
    Color? background,
    Color? side,
    Color? card,
    Color? line,
    Color? text,
    Color? muted,
    Color? ink,
    Color? onInk,
    Color? bad,
    Color? badSoft,
    Color? accent,
    Color? chip,
    Color? hover,
    Color? shadow,
    Color? shadowStrong,
  }) => LogbookColors(
    background: background ?? this.background,
    side: side ?? this.side,
    card: card ?? this.card,
    line: line ?? this.line,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    ink: ink ?? this.ink,
    onInk: onInk ?? this.onInk,
    bad: bad ?? this.bad,
    badSoft: badSoft ?? this.badSoft,
    accent: accent ?? this.accent,
    chip: chip ?? this.chip,
    hover: hover ?? this.hover,
    shadow: shadow ?? this.shadow,
    shadowStrong: shadowStrong ?? this.shadowStrong,
  );

  @override
  LogbookColors lerp(LogbookColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return LogbookColors(
      background: mix(background, other.background),
      side: mix(side, other.side),
      card: mix(card, other.card),
      line: mix(line, other.line),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      ink: mix(ink, other.ink),
      onInk: mix(onInk, other.onInk),
      bad: mix(bad, other.bad),
      badSoft: mix(badSoft, other.badSoft),
      accent: mix(accent, other.accent),
      chip: mix(chip, other.chip),
      hover: mix(hover, other.hover),
      shadow: mix(shadow, other.shadow),
      shadowStrong: mix(shadowStrong, other.shadowStrong),
    );
  }
}

/// The face of the interface.
const interfaceFont = 'Figtree';

/// The style of a date: Fraunces, a serif with soft curves, at the optical
/// size it is meant for at this size.
TextStyle dateStyle() => const TextStyle(
  fontFamily: 'Fraunces',
  fontSize: 22,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.11,
  fontVariations: [FontVariation('opsz', 22), FontVariation('wght', 700)],
);

/// The style of a small outlined pill button: a card-colored pill with a
/// hairline, lifted by a soft shadow of its own shape. The label is in the
/// interface font; a [TextStyle] given to a button replaces its default,
/// which carries the font.
ButtonStyle pillButtonStyle(
  BuildContext context, {
  required Color foreground,
  double? fontSize,
  bool compact = false,
}) {
  final colors = LogbookColors.of(context);
  final label = Theme.of(context).textTheme.labelLarge;
  return OutlinedButton.styleFrom(
    foregroundColor: foreground,
    backgroundColor: colors.card,
    side: BorderSide(color: colors.line),
    shape: const StadiumBorder(),
    elevation: 1,
    shadowColor: colors.shadow,
    surfaceTintColor: Colors.transparent,
    textStyle: fontSize == null ? label : label?.copyWith(fontSize: fontSize),
    visualDensity: compact ? VisualDensity.compact : null,
  );
}

/// [color] with [alpha] in place of its own opacity, 0 to 1.
Color tint(Color color, double alpha) => color.withValues(alpha: alpha);

ThemeData buildTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark
      ? LogbookColors.dark
      : LogbookColors.light;
  return ThemeData(
    fontFamily: interfaceFont,
    colorScheme: ColorScheme.fromSeed(
      seedColor: LogbookColors.light.accent,
      brightness: brightness,
      surface: colors.background,
      onSurface: colors.text,
      primary: colors.accent,
      error: colors.bad,
    ),
    scaffoldBackgroundColor: colors.background,
    dividerColor: colors.line,
    hoverColor: colors.hover,
    extensions: [colors],
  );
}
