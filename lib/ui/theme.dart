import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

const ink = Color(0xFF0B0C0E);
const paper = Color(0xFFF4F1EA);
final muted = paper.withValues(alpha: 0.64);
final hairline = paper.withValues(alpha: 0.12);

ThemeData appTheme() {
  const body = 'InstrumentSans';
  const display = 'Bricolage';
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF6E7F8A),
    brightness: Brightness.dark,
    surface: ink,
    onSurface: paper,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: ink,
    fontFamily: body,
    splashFactory: InkSparkle.splashFactory,
    actionIconTheme: ActionIconThemeData(backButtonIconBuilder: (_) => const UIcon('back')),
    textTheme: TextTheme(
      displaySmall: const TextStyle(
        fontFamily: display,
        fontSize: 34,
        height: 1.06,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: paper,
      ),
      headlineSmall: const TextStyle(
        fontFamily: display,
        fontSize: 26,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: paper,
      ),
      titleLarge: const TextStyle(
        fontFamily: display,
        fontSize: 19,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: paper,
      ),
      titleMedium: const TextStyle(
        fontFamily: body,
        fontSize: 16,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: paper,
      ),
      bodyLarge: const TextStyle(fontFamily: body, fontSize: 17, height: 1.5, color: paper),
      bodyMedium: TextStyle(fontFamily: body, fontSize: 14, height: 1.4, color: muted),
      labelMedium: TextStyle(
        fontFamily: body,
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w500,
        color: muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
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
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: UIcon(icon, size: size, color: onTap == null ? color.withValues(alpha: 0.3) : color),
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
  backgroundColor: const Color(0xFF15171A),
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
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
    padding: const EdgeInsets.fromLTRB(24, 24, 12, 12),
    child: Row(
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.headlineSmall)),
        ?trailing,
        UIconButton('close', label: 'Close', onTap: () => Navigator.pop(context)),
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
