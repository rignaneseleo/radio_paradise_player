import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'theme.dart';

/// Where a picture is still loading.
const blankColor = Color(0xFF232128);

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
      child: transparent ? null : const ColoredBox(color: blankColor),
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

/// Runs the station's photo slideshow for a song and hands the current picture to [builder]. That is
/// the cover when photos are off.
class Slides extends StatefulWidget {
  const Slides({
    super.key,
    required this.song,
    required this.fallback,
    required this.photos,
    required this.moving,
    required this.builder,
    this.next = const [],
  });

  /// Gets the address of the picture, and how long a change to it should take.
  final Widget Function(BuildContext, String url, Duration fade) builder;
  final Song? song;

  /// Songs whose picture should be ready for a skip.
  final List<Song> next;
  final String fallback;
  final bool photos;

  /// Photos only change while music plays.
  final bool moving;

  @override
  State<Slides> createState() => _SlidesState();
}

class _SlidesState extends State<Slides> {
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
  void didUpdateWidget(Slides old) {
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
    return widget.builder(context, url, Duration(milliseconds: still ? 0 : (_newSong ? 300 : 1400)));
  }
}

/// The current picture, sharp and framed. Fills its space as far as the shape of a photo allows.
class Photo extends StatelessWidget {
  const Photo({super.key, required this.url, required this.cover, required this.fade});

  final String url;
  final String cover;
  final Duration fade;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final isCover = url == cover;
    return LayoutBuilder(
      builder: (context, box) {
        // Too little room for a picture, for example with very large text.
        if (box.maxHeight < 48) return const SizedBox.shrink();
        final aspect = isCover ? 1.0 : (box.maxWidth / box.maxHeight).clamp(1.0, 16 / 9);
        return Center(
          child: AspectRatio(
            aspectRatio: aspect,
            // The zoom must not spill out of the frame.
            child: ClipRRect(
              borderRadius: BorderRadius.circular(corner),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Something to look at while the first photo loads, or if it can't.
                  if (!isCover && cover.isNotEmpty) NetImage(cover),
                  AnimatedSwitcher(
                    duration: fade,
                    layoutBuilder: (current, previous) =>
                        Stack(fit: StackFit.expand, children: [...previous, ?current]),
                    child: _Drift(
                      key: ValueKey(url),
                      enabled: !still && !isCover,
                      child: NetImage(url, transparent: !isCover),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A dark, blurred copy of the picture, to fill the screen behind everything.
///
/// The blur is worked out once per picture on a tiny copy. Blurring live would do it again for every
/// frame, and the progress bar never stops moving.
class Ambient extends StatefulWidget {
  const Ambient({super.key, required this.url, required this.fade});

  final String url;
  final Duration fade;

  @override
  State<Ambient> createState() => _AmbientState();
}

class _AmbientState extends State<Ambient> {
  static const _size = 48;
  ui.Image? _image;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (info, _) => _blur(info),
    // Keeps the colours of the picture before.
    onError: (_, _) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _load();
  }

  @override
  void didUpdateWidget(Ambient old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  void _load() {
    _stream?.removeListener(_listener);
    if (widget.url.isEmpty) return;
    _stream = ResizeImage(
      CachedNetworkImageProvider(widget.url),
      width: _size,
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  void _blur(ImageInfo info) {
    final source = info.image;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final area = Rect.fromLTWH(0, 0, _size.toDouble(), _size.toDouble());
    canvas.clipRect(area);
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      area,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7, tileMode: TileMode.clamp),
    );
    // Dark enough for white text on the brightest photo.
    canvas.drawRect(area, Paint()..color = ink.withValues(alpha: 0.68));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_size, _size);
    picture.dispose();
    info.dispose();
    if (mounted) setState(() => _image = image);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: widget.fade,
    layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: _image == null
        ? const SizedBox.expand()
        : RawImage(
            key: ObjectKey(_image),
            image: _image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          ),
  );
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
        padding: const EdgeInsets.fromLTRB(edge, 8, 12, 8),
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

/// A channel's wide picture, darkened on the left with its own colour so white text is readable on it.
class ShadedBanner extends StatefulWidget {
  const ShadedBanner(this.url, {super.key});

  final String url;

  @override
  State<ShadedBanner> createState() => _ShadedBannerState();
}

class _ShadedBannerState extends State<ShadedBanner> {
  static final _shades = <String, Color>{};
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) => _measure(info), onError: (_, _) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _load();
  }

  @override
  void didUpdateWidget(ShadedBanner old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  void _load() {
    _stream?.removeListener(_listener);
    if (widget.url.isEmpty || _shades.containsKey(widget.url)) return;
    _stream = ResizeImage(
      CachedNetworkImageProvider(widget.url),
      width: 16,
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  Future<void> _measure(ImageInfo info) async {
    final url = widget.url;
    final width = info.image.width;
    final data = await info.image.toByteData();
    info.dispose();
    if (data == null) return;
    _shades[url] = shadeOf(data.buffer.asUint8List(), width);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shade = _shades[widget.url] ?? blankColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        NetImage(widget.url),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [shade, shade.withValues(alpha: 0.86), shade.withValues(alpha: 0)],
              stops: const [0, 0.4, 0.85],
            ),
          ),
        ),
      ],
    );
  }
}

/// The average colour of the left half of an RGBA image, made dark.
Color shadeOf(List<int> rgba, int width) {
  var r = 0, g = 0, b = 0, n = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if ((i ~/ 4) % width >= width / 2) continue;
    r += rgba[i];
    g += rgba[i + 1];
    b += rgba[i + 2];
    n++;
  }
  if (n == 0) return blankColor;
  final hsl = HSLColor.fromColor(Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n));
  return hsl.withLightness(0.15).withSaturation(hsl.saturation.clamp(0, 0.55)).toColor();
}
