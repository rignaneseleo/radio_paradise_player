import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

// The screens stay neutral: one font, white on near-black. All colour comes from the photos.
const ink = Color(0xFF15131A);
const paper = Color(0xFFFFFFFF);
final muted = paper.withValues(alpha: 0.7);
final hairline = paper.withValues(alpha: 0.16);

/// The margin on both sides of every screen.
const edge = 24.0;

/// The corners of pictures, sheets and boxes.
const corner = 16.0;

/// The space around the shape of a small icon button. Pulling a button out by this much lines the
/// icon up with the margin.
const iconInset = 13.0;

ThemeData appTheme() {
  const font = 'Figtree';
  TextStyle style(double size, double height, FontWeight weight, {double spacing = 0, Color color = paper}) =>
      TextStyle(
        fontFamily: font,
        fontSize: size,
        height: height,
        fontWeight: weight,
        letterSpacing: spacing,
        color: color,
      );
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: ink,
      brightness: Brightness.dark,
      surface: ink,
      onSurface: paper,
      primary: paper,
      onPrimary: ink,
    ),
    scaffoldBackgroundColor: ink,
    fontFamily: font,
    splashFactory: InkSparkle.splashFactory,
    actionIconTheme: ActionIconThemeData(backButtonIconBuilder: (_) => const UIcon('back')),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF26232D),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner)),
    ),
    textTheme: TextTheme(
      displaySmall: style(28, 1.15, FontWeight.w700, spacing: -0.5),
      headlineSmall: style(22, 1.2, FontWeight.w700, spacing: -0.3),
      titleLarge: style(17, 1.3, FontWeight.w600),
      titleMedium: style(16, 1.3, FontWeight.w600),
      bodyLarge: style(16, 1.5, FontWeight.w400),
      bodyMedium: style(14, 1.4, FontWeight.w400, color: muted),
      labelMedium: style(
        13,
        1.3,
        FontWeight.w500,
        color: muted,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  );
}

/// Untitled UI icon from assets/icons.
class UIcon extends StatelessWidget {
  const UIcon(this.name, {super.key, this.size = 24, this.color = paper});

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/$name.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}

class UIconButton extends StatelessWidget {
  const UIconButton(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
    this.size = 24,
    this.color = paper,
    this.marked = false,
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final Color color;

  /// Shows a dot below the icon, for something that is on.
  final bool marked;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        UIcon(icon, size: size, color: onTap == null ? color.withValues(alpha: 0.3) : color),
        if (marked) const Positioned(bottom: -8, child: CircleAvatar(radius: 2.5, backgroundColor: paper)),
      ],
    ),
  );
}

/// Rounded sheet used for every secondary view.
Future<T?> showSheet<T>(
  BuildContext context,
  Widget Function(ScrollController) builder, {
  double initial = 0.72,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // Readable on wide screens, and next to the controls on a half-open foldable.
  constraints: const BoxConstraints(maxWidth: 600),
  anchorPoint: const Offset(double.maxFinite, double.maxFinite),
  backgroundColor: ink,
  clipBehavior: Clip.antiAlias,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(corner))),
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: initial,
    minChildSize: 0.4,
    maxChildSize: 0.96,
    builder: (_, controller) => builder(controller),
  ),
);

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(edge, 24, edge - iconInset, 12),
    child: Row(
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.headlineSmall)),
        ?trailing,
        UIconButton('close', label: 'Close', size: 22, color: muted, onTap: () => Navigator.pop(context)),
      ],
    ),
  );
}

String clock(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  final h = s ~/ 3600;
  final mm = (s % 3600) ~/ 60;
  final ss = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${mm.toString().padLeft(2, '0')}:$ss' : '$mm:$ss';
}
