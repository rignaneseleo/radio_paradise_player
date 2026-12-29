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
          listenable: Listenable.merge([scope.radio.state, scope.store]),
          builder: (context, _) {
            final s = scope.radio.state.value;
            if (s.channel == null) return ChannelPicker(state: s);
            return CoverAccent(
              cover: s.song?.cover ?? '',
              builder: (context, colors) =>
                  _Player(state: s, accent: colors.primary, onAccent: colors.onPrimary),
            );
          },
        ),
      ),
    );
  }
}

/// How the picture and the controls share the screen.
enum _Shape {
  /// Phones: controls over the lower part of the picture.
  phone,

  /// Upright tablets: picture on top, controls and the queue next to each other below.
  tall,

  /// Landscape and unfolded screens: picture left, controls right.
  side,

  /// A foldable standing half open, like a laptop: picture above the fold, controls below.
  tabletop,
}

class _Player extends StatelessWidget {
  const _Player({required this.state, required this.accent, required this.onAccent});

  final RadioState state;
  final Color accent;
  final Color onAccent;

  /// Keeps the slideshow going when the layout changes, for example on unfolding.
  static final _art = GlobalKey();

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
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final fold = _fold(media);
    final shape = _shape(size, fold);
    final hasQueue = state.upcoming.isNotEmpty;

    final art = _Faded(
      axis: shape == _Shape.side ? Axis.horizontal : Axis.vertical,
      child: Backdrop(
        key: _art,
        song: state.song,
        fallback: state.channel!.image,
        photos: Scope.of(context).store.showPhotos,
        moving: state.playing,
        next: state.upcoming.take(2).toList(),
      ),
    );
    final topBar = _TopBar(state: state, accent: accent);
    Widget panel({bool showNext = true}) =>
        _Panel(state: state, accent: accent, onAccent: onAccent, showNext: showNext);

    switch (shape) {
      case _Shape.side:
        final width = fold == null ? (size.width * 0.46).clamp(340.0, 480.0) : size.width - fold.right;
        final queue = hasQueue && size.height >= 720;
        return Row(
          children: [
            Expanded(child: art),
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
                        child: SingleChildScrollView(child: panel(showNext: false)),
                      ),
                      Expanded(
                        child: _Queue(state: state, accent: accent),
                      ),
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
            Expanded(
              flex: 58,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  art,
                  Positioned(top: 0, left: 0, right: 0, child: SafeArea(bottom: false, child: topBar)),
                ],
              ),
            ),
            Expanded(
              flex: 42,
              child: SafeArea(
                top: false,
                bottom: !queue,
                child: queue
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 11, child: SingleChildScrollView(child: panel(showNext: false))),
                          Expanded(
                            flex: 9,
                            child: _Queue(state: state, accent: accent),
                          ),
                        ],
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: SingleChildScrollView(child: panel()),
                        ),
                      ),
              ),
            ),
          ],
        );

      case _Shape.tabletop:
        return Column(
          children: [
            SizedBox(
              height: fold!.top,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  art,
                  Positioned(top: 0, left: 0, right: 0, child: SafeArea(bottom: false, child: topBar)),
                ],
              ),
            ),
            SizedBox(height: fold.height),
            Expanded(
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: SingleChildScrollView(reverse: true, child: panel()),
                  ),
                ),
              ),
            ),
          ],
        );

      case _Shape.phone:
        return LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              Positioned(top: 0, left: 0, right: 0, height: box.maxHeight * 0.66, child: art),
              SafeArea(
                child: Column(
                  children: [
                    topBar,
                    // Keeps the controls reachable with very large text.
                    Expanded(child: SingleChildScrollView(reverse: true, child: panel())),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }
}

/// The songs coming up, always in view where there is room.
class _Queue extends StatelessWidget {
  const _Queue({required this.state, required this.accent});

  final RadioState state;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final radio = Scope.of(context).radio;
    final items = state.upcomingIndexes;
    return ListView.builder(
      padding: EdgeInsets.only(top: 24, bottom: 16 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length + 1,
      itemBuilder: (context, n) => n == 0
          ? Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Up next', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: accent)),
            )
          : SongTile(song: state.songs[items[n - 1]], onTap: () => radio.skipToIndex(items[n - 1])),
    );
  }
}

/// Melts the picture into the background towards the controls.
class _Faded extends StatelessWidget {
  const _Faded({required this.axis, required this.child});

  final Axis axis;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final vertical = axis == Axis.vertical;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
              end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
              colors: [
                ink.withValues(alpha: vertical ? 0.55 : 0),
                ink.withValues(alpha: 0),
                ink.withValues(alpha: vertical ? 0.1 : 0),
                ink.withValues(alpha: 0.78),
                ink,
              ],
              stops: const [0, 0.22, 0.45, 0.8, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state, required this.accent});

  final RadioState state;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final sleeping = state.sleep != SleepMode.off;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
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
            label: 'Sleep timer',
            color: sleeping ? accent : paper,
            onTap: () => showSleep(context),
          ),
          UIconButton('menu', label: 'Menu', onTap: () => showMenuSheet(context)),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.state, required this.accent, required this.onAccent, required this.showNext});

  final RadioState state;
  final Color accent;
  final Color onAccent;

  /// Whether to name the next song. Not needed when the queue is in view.
  final bool showNext;

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final radio = scope.radio;
    final t = Theme.of(context).textTheme;
    final song = state.song;
    final liked = song != null && scope.store.isLiked(song);
    final next = showNext ? state.upcoming.firstOrNull : null;
    final title = song?.title ?? '';
    // The five buttons need 276.
    final side = MediaQuery.sizeOf(context).width < 340 ? 16.0 : 24.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(side, 24, side, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.error != null) ...[
            Text(state.error!, style: t.titleMedium?.copyWith(color: accent)),
            const SizedBox(height: 12),
          ],
          Text(
            title.isEmpty ? state.channel!.title : title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: t.displaySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song?.artist ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyLarge,
                    ),
                    if ((song?.albumLine ?? '').isNotEmpty)
                      Text(
                        song!.albumLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium,
                      ),
                  ],
                ),
              ),
              if (song != null && song.hasDetails) ...[
                UIconButton(
                  'comments',
                  label: 'Votes and comments',
                  onTap: () => showDetails(context, song, tab: SongTab.comments),
                ),
                UIconButton(
                  'share',
                  label: 'Share or open in another app',
                  onTap: () => showShare(context, song),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          if (!state.isStream) _Progress(radio: radio, song: song, accent: accent),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              UIconButton(
                liked ? 'heart_fill' : 'heart',
                label: liked ? 'Remove from liked songs' : 'Like this song',
                color: liked ? accent : paper,
                onTap: song == null || !song.hasDetails
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        scope.account.toggleLike(song);
                      },
              ),
              UIconButton(
                'skip_prev',
                label: 'Previous or restart',
                size: 26,
                onTap: state.isStream ? null : radio.skipToPrevious,
              ),
              _PlayButton(state: state, accent: accent, onAccent: onAccent),
              UIconButton(
                'skip_next',
                label: 'Skip song',
                size: 26,
                onTap: state.isStream ? null : radio.skipToNext,
              ),
              UIconButton(
                'lyrics',
                label: 'Lyrics and artist',
                onTap: song == null || !song.hasDetails ? null : () => showDetails(context, song),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (next != null)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showQueue(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Text('Next', style: t.labelMedium?.copyWith(color: accent)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${next.title}, ${next.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium,
                      ),
                    ),
                    UIcon('queue', size: 20, color: muted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.state, required this.accent, required this.onAccent});

  final RadioState state;
  final Color accent;
  final Color onAccent;

  @override
  Widget build(BuildContext context) {
    final radio = Scope.of(context).radio;
    final active = state.playing || state.loading;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: active ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Duration(milliseconds: still ? 0 : 280),
        curve: Curves.easeOutCubic,
        width: 84,
        height: 84,
        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(active ? 28 : 42)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(active ? 28 : 42),
            onTap: () {
              HapticFeedback.lightImpact();
              active ? radio.pause() : radio.play();
            },
            child: Center(
              child: state.loading
                  ? SizedBox.square(
                      dimension: 28,
                      child: CircularProgressIndicator(strokeWidth: 3, color: onAccent),
                    )
                  : UIcon(active ? 'pause' : 'play', size: 32, color: onAccent),
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatefulWidget {
  const _Progress({required this.radio, required this.song, required this.accent});

  final RadioHandler radio;
  final Song? song;
  final Color accent;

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
                activeTrackColor: widget.accent,
                inactiveTrackColor: hairline,
                thumbColor: widget.accent,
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
