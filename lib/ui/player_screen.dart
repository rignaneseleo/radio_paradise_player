import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../models.dart';
import '../player.dart';
import 'artwork.dart';
import 'sheets.dart';
import 'theme.dart';

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([scope.radio.state, scope.radio.network, scope.store]),
          builder: (context, _) {
            final s = scope.radio.state.value;
            if (s.channel == null) return ChannelPicker(state: s);
            return _Player(state: s);
          },
        ),
      ),
    );
  }
}

/// How the picture and the controls share the screen.
enum _Shape {
  /// Phones: picture on top, controls below.
  phone,

  /// Upright tablets: picture on top, controls and the queue next to each other below.
  tall,

  /// Landscape and unfolded screens: picture left, controls right.
  side,

  /// A foldable standing half open, like a laptop: picture above the fold, controls below.
  tabletop,
}

class _Player extends StatelessWidget {
  const _Player({required this.state});

  final RadioState state;

  /// The fold, when it splits the screen in two: half open, or a real gap.
  static Rect? _fold(MediaQueryData media) {
    for (final f in media.displayFeatures) {
      final folds = f.type == DisplayFeatureType.fold || f.type == DisplayFeatureType.hinge;
      final splits = f.state == DisplayFeatureState.postureHalfOpened || f.bounds.shortestSide > 0;
      if (folds && splits) return f.bounds;
    }
    return null;
  }

  static _Shape _shape(Size size, Rect? fold) {
    if (fold != null) return fold.width > fold.height ? _Shape.tabletop : _Shape.side;
    if (size.aspectRatio > 1.1) return _Shape.side;
    if (size.width < 600) return _Shape.phone;
    // Unfolded screens are close to square: too wide for the phone layout.
    return size.aspectRatio > 0.8 ? _Shape.side : _Shape.tall;
  }

  @override
  Widget build(BuildContext context) => Slides(
    song: state.song,
    fallback: state.channel!.image,
    photos: Scope.of(context).store.showPhotos && !Scope.of(context).radio.savesData,
    moving: state.playing,
    next: state.upcoming.take(2).toList(),
    builder: (context, url, fade) => Stack(
      fit: StackFit.expand,
      children: [
        Ambient(url: url, fade: fade),
        _layout(context, Photo(url: url, cover: state.song?.cover ?? '', fade: fade)),
      ],
    ),
  );

  Widget _layout(BuildContext context, Widget photo) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final fold = _fold(media);
    final shape = _shape(size, fold);
    final hasQueue = state.upcoming.isNotEmpty;
    final topBar = _TopBar(state: state);
    Widget panel({bool showQueue = true}) => _Panel(state: state, showQueue: showQueue && hasQueue);

    switch (shape) {
      case _Shape.side:
        final width = fold == null ? (size.width * 0.46).clamp(340.0, 480.0) : size.width - fold.right;
        final queue = hasQueue && size.height >= 720;
        return Row(
          children: [
            Expanded(
              child: SafeArea(
                right: false,
                child: Padding(padding: const EdgeInsets.all(edge), child: photo),
              ),
            ),
            if (fold != null) SizedBox(width: fold.width),
            SizedBox(
              width: width,
              child: SafeArea(
                left: false,
                bottom: !queue,
                child: Column(
                  children: [
                    topBar,
                    if (queue) ...[
                      // Room for the queue, whatever the title and text size.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: size.height * 0.6),
                        child: SingleChildScrollView(child: panel(showQueue: false)),
                      ),
                      Expanded(child: _Queue(state: state)),
                    ] else
                      Expanded(
                        child: Center(child: SingleChildScrollView(child: panel())),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );

      case _Shape.tall:
        final queue = hasQueue && size.width >= 720;
        return Column(
          children: [
            Expanded(flex: 58, child: SafeArea(bottom: false, child: _under(topBar, photo))),
            Expanded(
              flex: 42,
              child: SafeArea(
                top: false,
                bottom: !queue,
                child: queue
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 11, child: SingleChildScrollView(child: panel(showQueue: false))),
                          Expanded(flex: 9, child: _Queue(state: state)),
                        ],
                      )
                    : _centred(panel()),
              ),
            ),
          ],
        );

      case _Shape.tabletop:
        return Column(
          children: [
            SizedBox(
              height: fold!.top,
              child: SafeArea(
                bottom: false,
                child: Padding(padding: const EdgeInsets.only(bottom: 16), child: _under(topBar, photo)),
              ),
            ),
            SizedBox(height: fold.height),
            Expanded(child: SafeArea(top: false, child: _centred(panel()))),
          ],
        );

      case _Shape.phone:
        return SafeArea(
          child: Column(
            children: [
              topBar,
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: edge),
                          child: photo,
                        ),
                      ),
                      // Takes the height it needs, the picture gets the rest. Scrolls with very large text.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight),
                        child: SingleChildScrollView(reverse: true, child: panel()),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }

  static Widget _under(Widget topBar, Widget photo) => Column(
    children: [
      topBar,
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: edge),
          child: photo,
        ),
      ),
    ],
  );

  static Widget _centred(Widget panel) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SingleChildScrollView(reverse: true, child: panel),
    ),
  );
}

/// The songs coming up, always in view where there is room.
class _Queue extends StatelessWidget {
  const _Queue({required this.state});

  final RadioState state;

  @override
  Widget build(BuildContext context) {
    final radio = Scope.of(context).radio;
    final items = state.upcomingIndexes;
    return ListView.builder(
      padding: EdgeInsets.only(top: 24, bottom: 16 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length + 1,
      itemBuilder: (context, n) => n == 0
          ? Padding(
              padding: const EdgeInsets.fromLTRB(edge, 0, edge, 8),
              child: Text('Up next', style: Theme.of(context).textTheme.titleLarge),
            )
          : SongTile(song: state.songs[items[n - 1]], onTap: () => radio.skipToIndex(items[n - 1])),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state});

  final RadioState state;

  @override
  Widget build(BuildContext context) {
    final sleeping = state.sleep != SleepMode.off;
    return Padding(
      padding: const EdgeInsets.fromLTRB(edge - 12, 4, edge - 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(corner),
                onTap: () => showChannels(context),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          state.channel!.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: 'Channel ${state.channel!.title}, change',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const UIcon('chevron_down', size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
          UIconButton(
            'moon',
            label: sleeping ? 'Sleep timer, on' : 'Sleep timer',
            marked: sleeping,
            onTap: () => showSleep(context),
          ),
          UIconButton('menu', label: 'Menu', onTap: () => showMenuSheet(context)),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.state, required this.showQueue});

  final RadioState state;

  /// Whether to offer the queue. Not needed when it is in view.
  final bool showQueue;

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final radio = scope.radio;
    final t = Theme.of(context).textTheme;
    final song = state.song;
    final title = song?.title ?? '';
    final byline = [song?.artist ?? '', song?.album ?? ''].where((s) => s.isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(edge, 24, edge, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.error != null) ...[Text(state.error!, style: t.titleMedium), const SizedBox(height: 12)],
          Text(
            title.isEmpty ? state.channel!.title : title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.displaySmall,
          ),
          const SizedBox(height: 6),
          Text(
            byline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodyLarge?.copyWith(color: muted),
          ),
          const SizedBox(height: 20),
          if (!state.isStream) _Progress(radio: radio, song: song),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              UIconButton(
                'skip_prev',
                label: 'Previous or restart',
                size: 28,
                onTap: state.isStream ? null : radio.skipToPrevious,
              ),
              const SizedBox(width: 32),
              _PlayButton(state: state),
              const SizedBox(width: 32),
              UIconButton(
                'skip_next',
                label: 'Skip song',
                size: 28,
                onTap: state.isStream ? null : radio.skipToNext,
              ),
            ],
          ),
          const SizedBox(height: 20),
          _Actions(song: song, showQueue: showQueue),
        ],
      ),
    );
  }
}

/// Everything about the song besides playing it, in one quiet row.
class _Actions extends StatelessWidget {
  const _Actions({required this.song, required this.showQueue});

  final Song? song;
  final bool showQueue;

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final s = song != null && song!.hasDetails ? song : null;
    final liked = s != null && scope.store.isLiked(s);
    Widget button(String icon, String label, void Function(Song)? onTap, {Color? color}) => UIconButton(
      icon,
      label: label,
      size: 22,
      color: color ?? muted,
      onTap: s == null || onTap == null ? null : () => onTap(s),
    );
    return SizedBox(
      height: 48,
      child: LayoutBuilder(
        builder: (context, box) => OverflowBox(
          // Lines the outer icons up with the margin.
          maxWidth: box.maxWidth + 2 * iconInset,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              button(liked ? 'heart_fill' : 'heart', liked ? 'Remove from liked songs' : 'Like this song', (
                s,
              ) {
                HapticFeedback.lightImpact();
                scope.account.toggleLike(s);
              }, color: liked ? paper : null),
              button('lyrics', 'Lyrics and artist', (s) => showDetails(context, s)),
              button('comments', 'Votes and comments', (s) => showDetails(context, s, tab: SongTab.comments)),
              button('share', 'Share or open in another app', (s) => showShare(context, s)),
              if (showQueue)
                UIconButton(
                  'queue',
                  label: 'Up next',
                  size: 22,
                  color: muted,
                  onTap: () => showUpNext(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.state});

  final RadioState state;

  @override
  Widget build(BuildContext context) {
    final radio = Scope.of(context).radio;
    final active = state.playing || state.loading;
    return Semantics(
      button: true,
      label: active ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 72,
        child: Material(
          color: paper,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.lightImpact();
              active ? radio.pause() : radio.play();
            },
            child: Center(
              child: state.loading
                  ? SizedBox.square(
                      dimension: 28,
                      child: CircularProgressIndicator(strokeWidth: 3, color: ink),
                    )
                  : UIcon(active ? 'pause' : 'play', size: 28, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatefulWidget {
  const _Progress({required this.radio, required this.song});

  final RadioHandler radio;
  final Song? song;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final total = widget.song?.duration ?? Duration.zero;
    final labels = Theme.of(context).textTheme.labelMedium;
    return StreamBuilder<Duration>(
      stream: widget.radio.position,
      builder: (context, snap) {
        final max = total.inMilliseconds.toDouble();
        final pos = (_drag ?? (snap.data ?? Duration.zero).inMilliseconds.toDouble()).clamp(0.0, max);
        return Column(
          children: [
            SliderTheme(
              data: SliderThemeData(
                trackHeight: 4,
                activeTrackColor: paper,
                inactiveTrackColor: hairline,
                thumbColor: paper,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 6,
                  elevation: 0,
                  pressedElevation: 0,
                ),
                trackShape: const _FullWidthTrack(),
              ),
              child: SizedBox(
                height: 32,
                child: Slider(
                  max: max <= 0 ? 1 : max,
                  value: pos,
                  semanticFormatterCallback: (v) => clock(Duration(milliseconds: v.round())),
                  onChanged: max <= 0 ? null : (v) => setState(() => _drag = v),
                  onChangeEnd: (v) async {
                    await widget.radio.seek(Duration(milliseconds: v.round()));
                    if (mounted) setState(() => _drag = null);
                  },
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(clock(Duration(milliseconds: pos.round())), style: labels),
                Text(clock(total), style: labels),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _FullWidthTrack extends RoundedRectSliderTrackShape {
  const _FullWidthTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final h = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(offset.dx, offset.dy + (parentBox.size.height - h) / 2, parentBox.size.width, h);
  }
}
