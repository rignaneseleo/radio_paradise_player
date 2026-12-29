import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'theme.dart';

class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.width, this.height, this.cacheWidth, this.transparent = false});

  final String url;
  final double? width;
  final double? height;
  final int? cacheWidth;

  /// Shows what is behind it, not a grey box, until the image is there.
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    final blank = SizedBox(
      width: width,
      height: height,
      child: transparent ? null : const ColoredBox(color: Color(0xFF23262A)),
    );
    if (url.isEmpty) return blank;
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      memCacheWidth: cacheWidth,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 250),
      placeholder: (_, _) => blank,
      errorWidget: (_, _, _) => blank,
    );
  }
}

/// The station's photo slideshow for a song, or its cover when photos are off.
class Backdrop extends StatefulWidget {
  const Backdrop({
    super.key,
    required this.song,
    required this.fallback,
    required this.photos,
    required this.moving,
    this.next = const [],
  });

  final Song? song;

  /// Songs whose picture should be ready for a skip.
  final List<Song> next;
  final String fallback;
  final bool photos;

  /// Photos only change while music plays.
  final bool moving;

  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop> {
  static const _hold = Duration(seconds: 14);
  Timer? _timer;
  int _i = 0;

  /// A new song shows quickly, the slideshow fades slowly.
  bool _newSong = true;

  List<String> get _slides => _slidesOf(widget.song);
  List<String> _slidesOf(Song? s) => widget.photos ? (s?.slides ?? const []) : const [];

  void _prepareNext() {
    for (final song in widget.next) {
      final url = _slidesOf(song).firstOrNull ?? song.cover;
      if (url.isEmpty) continue;
      unawaited(precacheImage(CachedNetworkImageProvider(url), context, onError: (_, _) {}));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepareNext();
  }

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(Backdrop old) {
    super.didUpdateWidget(old);
    if (old.song?.eventId != widget.song?.eventId || old.photos != widget.photos) {
      _i = 0;
      _newSong = true;
      _prepareNext();
    }
    if (old.moving != widget.moving || old.photos != widget.photos) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!widget.moving || !widget.photos) return;
    _timer = Timer.periodic(_hold, (_) => _advance());
  }

  Future<void> _advance() async {
    final slides = _slides;
    if (slides.length < 2) return;
    final next = (_i + 1) % slides.length;
    // Load first, so a slow network never shows an empty frame.
    var ok = true;
    await precacheImage(CachedNetworkImageProvider(slides[next]), context, onError: (_, _) => ok = false);
    if (mounted && ok && identical(slides, _slides)) {
      setState(() {
        _i = next;
        _newSong = false;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    final cover = widget.song?.cover ?? '';
    final url = slides.isNotEmpty ? slides[_i % slides.length] : (cover.isNotEmpty ? cover : widget.fallback);
    final still = MediaQuery.disableAnimationsOf(context);
    // The zoom must not spill past the gradient that covers this area.
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Something to look at while the first photo loads, or if it can't.
          if (slides.isNotEmpty && cover.isNotEmpty) NetImage(cover),
          AnimatedSwitcher(
            duration: Duration(milliseconds: still ? 0 : (_newSong ? 300 : 1400)),
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: _Drift(
              key: ValueKey(url),
              enabled: !still && slides.isNotEmpty,
              child: NetImage(url, transparent: slides.isNotEmpty),
            ),
          ),
        ],
      ),
    );
  }
}

/// A slow zoom that keeps still photos alive.
class _Drift extends StatelessWidget {
  const _Drift({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => !enabled
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 1.07),
          duration: const Duration(seconds: 16),
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: child,
        );
}

/// Accent colour taken from the cover art.
class CoverAccent extends StatefulWidget {
  const CoverAccent({super.key, required this.cover, required this.builder});

  final String cover;
  final Widget Function(BuildContext, ColorScheme) builder;

  @override
  State<CoverAccent> createState() => _CoverAccentState();
}

class _CoverAccentState extends State<CoverAccent> {
  ColorScheme? _scheme;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(CoverAccent old) {
    super.didUpdateWidget(old);
    if (old.cover != widget.cover) _read();
  }

  Future<void> _read() async {
    final cover = widget.cover;
    if (cover.isEmpty) return;
    try {
      final s = await ColorScheme.fromImageProvider(
        provider: CachedNetworkImageProvider(cover, maxWidth: 200),
        brightness: Brightness.dark,
      );
      if (mounted && cover == widget.cover) setState(() => _scheme = s);
    } catch (_) {
      // Keep the previous colour.
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _scheme ?? Theme.of(context).colorScheme);
}

class SongTile extends StatelessWidget {
  const SongTile({super.key, required this.song, this.onTap, this.trailing});

  final Song song;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 12, 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: NetImage(song.cover, width: 52, height: 52, cacheWidth: 160),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                  Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(clock(song.duration), style: t.labelMedium),
                ),
          ],
        ),
      ),
    );
  }
}
