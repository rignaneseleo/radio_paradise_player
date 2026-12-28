import 'package:material_ui/material_ui.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../main.dart';
import '../models.dart';
import '../player.dart';
import 'artwork.dart';
import 'theme.dart';

Future<void> _openUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

// Channels

void showChannels(BuildContext context) {
  final radio = Scope.of(context).radio..refreshChannels();
  showSheet<void>(
    context,
    initial: 0.9,
    (scroll) => ValueListenableBuilder(
      valueListenable: radio.state,
      builder: (context, s, _) => CustomScrollView(
        controller: scroll,
        slivers: [
          const SliverToBoxAdapter(child: SheetTitle('Channels')),
          _ChannelGrid(state: s, onPick: () => Navigator.pop(context)),
        ],
      ),
    ),
  );
}

/// First launch: pick something to listen to.
class ChannelPicker extends StatelessWidget {
  const ChannelPicker({super.key, required this.state});

  final RadioState state;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final radio = Scope.of(context).radio;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('What do you want to hear?', style: t.displaySmall),
                  const SizedBox(height: 8),
                  Text(Brand.tagline, style: t.bodyMedium),
                ],
              ),
            ),
          ),
          if (state.channels.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.all(24),
              sliver: SliverToBoxAdapter(
                child: state.error == null
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(state.error!, style: t.bodyLarge),
                          const SizedBox(height: 16),
                          FilledButton(onPressed: radio.refreshChannels, child: const Text('Try again')),
                        ],
                      ),
              ),
            )
          else
            _ChannelGrid(state: state),
        ],
      ),
    );
  }
}

class _ChannelGrid extends StatelessWidget {
  const _ChannelGrid({required this.state, this.onPick});

  final RadioState state;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final radio = Scope.of(context).radio;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.paddingOf(context).bottom),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 160 + 56 * scale,
        ),
        itemCount: state.channels.length,
        itemBuilder: (context, i) {
          final c = state.channels[i];
          final current = c.id == state.channel?.id;
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              radio.selectChannel(c);
              onPick?.call();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: current ? Border.all(color: paper, width: 3) : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox.expand(child: NetImage(c.image, cacheWidth: 512)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    current ? 'On now' : '${_thousands(c.listeners)} listening',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.labelMedium,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _thousands(int n) => '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

// Up next

void showQueue(BuildContext context) {
  final radio = Scope.of(context).radio;
  showSheet<void>(
    context,
    (scroll) => ValueListenableBuilder(
      valueListenable: radio.state,
      builder: (context, s, _) {
        final items = s.upcomingIndexes;
        return ListView.builder(
          controller: scroll,
          padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
          itemCount: items.length + 1,
          itemBuilder: (context, n) => n == 0
              ? SheetTitle(
                  'Up next',
                  trailing: TextButton(
                    onPressed: () {
                      radio.goLive();
                      Navigator.pop(context);
                    },
                    child: const Text('Back to live'),
                  ),
                )
              : SongTile(
                  song: s.songs[items[n - 1]],
                  onTap: () {
                    radio.skipToIndex(items[n - 1]);
                    Navigator.pop(context);
                  },
                ),
        );
      },
    ),
  );
}

// Lyrics and artist

void showDetails(BuildContext context, Song song) =>
    showSheet<void>(context, initial: 0.88, (scroll) => _Details(song: song, scroll: scroll));

class _Details extends StatefulWidget {
  const _Details({required this.song, required this.scroll});

  final Song song;
  final ScrollController scroll;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  Future<SongDetails>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= Scope.of(context).api.details(widget.song.songId);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final song = widget.song;
    return FutureBuilder(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        return ListView(
          controller: widget.scroll,
          padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            SheetTitle(song.title),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.artist, style: t.bodyLarge),
                  if (song.albumLine.isNotEmpty) Text(song.albumLine, style: t.bodyMedium),
                  const SizedBox(height: 28),
                  if (snap.hasError)
                    Text("Couldn't load the lyrics. Close this and try again.", style: t.bodyLarge)
                  else if (d == null)
                    const Center(
                      child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
                    )
                  else ...[
                    Text(
                      d.lyrics.isEmpty ? 'No lyrics for this one.' : d.lyrics,
                      style: d.lyrics.isEmpty
                          ? t.bodyMedium
                          : t.bodyLarge?.copyWith(fontSize: 19, height: 1.55),
                    ),
                    if (d.distribution.length == 10 && d.votes > 0) ...[
                      const SizedBox(height: 40),
                      Text('Rated ${d.rating} by ${_thousands(d.votes)} listeners', style: t.titleLarge),
                      const SizedBox(height: 16),
                      _Histogram(d.distribution),
                    ],
                    if (d.bio.isNotEmpty) ...[
                      const SizedBox(height: 40),
                      Text('About ${song.artist}', style: t.titleLarge),
                      const SizedBox(height: 12),
                      if (d.artistImage.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: AspectRatio(
                              aspectRatio: 16 / 10,
                              child: NetImage(d.artistImage, cacheWidth: 900),
                            ),
                          ),
                        ),
                      Text(d.bio, style: t.bodyLarge?.copyWith(fontSize: 16)),
                    ],
                  ],
                  const SizedBox(height: 28),
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: paper),
                    onPressed: () => _openUrl('${Brand.songUrl}${song.songId}'),
                    icon: const UIcon('external', size: 20),
                    label: const Text('Open on radioparadise.com'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Histogram extends StatelessWidget {
  const _Histogram(this.votes);

  final List<int> votes;

  @override
  Widget build(BuildContext context) {
    final max = votes.reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);
    return Semantics(
      label: 'Votes from 1 to 10',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < votes.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  children: [
                    Container(
                      height: 4 + 68 * votes[i] / max,
                      decoration: BoxDecoration(
                        color: votes[i] == max ? paper : paper.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('${i + 1}', style: Theme.of(context).textTheme.labelMedium),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Sleep timer

void showSleep(BuildContext context) {
  final radio = Scope.of(context).radio;
  showSheet<void>(
    context,
    initial: 0.6,
    (scroll) => ValueListenableBuilder(
      valueListenable: radio.state,
      builder: (context, s, _) {
        void pick(SleepMode m, [Duration? d]) {
          radio.setSleep(m, d);
          Navigator.pop(context);
        }

        final at = s.sleepAt;
        return ListView(
          controller: scroll,
          children: [
            const SheetTitle('Sleep timer'),
            if (at != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'Music stops at ${TimeOfDay.fromDateTime(at).format(context)}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            for (final m in const [15, 30, 45, 60, 90])
              _Option('$m minutes', onTap: () => pick(SleepMode.timed, Duration(minutes: m))),
            if (!s.isStream)
              _Option(
                'End of this song',
                selected: s.sleep == SleepMode.endOfSong,
                onTap: () => pick(SleepMode.endOfSong),
              ),
            if (s.sleep != SleepMode.off) _Option('Turn off', onTap: () => pick(SleepMode.off)),
          ],
        );
      },
    ),
  );
}

class _Option extends StatelessWidget {
  const _Option(this.title, {this.detail, this.selected = false, this.icon, required this.onTap});

  final String title;
  final String? detail;
  final bool selected;
  final String? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          child: Row(
            children: [
              if (icon != null) ...[UIcon(icon!, size: 22), const SizedBox(width: 16)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.titleMedium),
                    if (detail != null) Text(detail!, style: t.bodyMedium),
                  ],
                ),
              ),
              if (selected) const UIcon('check', size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

// Menu

/// Says plainly what reaches the listener's DAC.
String bitPerfectDetail(AudioOutput o, {required bool on}) {
  final dac = o.name.isEmpty ? 'your USB DAC' : o.name;
  if (!o.supported) return 'Needs Android 14 or later';
  if (o.active && on) return 'On. $dac gets the original audio, untouched';
  if (o.kind == OutputKind.usb && !o.offered) {
    return "$dac can't do this at 44.1 kHz, 16-bit on this phone. You still get lossless, but Android may resample it";
  }
  if (on && o.offered) return 'Ready. Starts when you play';
  if (on) {
    return o.kind == OutputKind.bluetooth
        ? 'Waiting for a USB DAC. Bluetooth compresses the sound again'
        : 'Waiting for a USB DAC';
  }
  return 'Sends lossless to a USB DAC untouched. The volume buttons may stop working, so turn your DAC or amp down first';
}

void showMenuSheet(BuildContext context) {
  final scope = Scope.of(context);
  final store = scope.store;
  scope.radio.refreshOutput();
  showSheet<void>(
    context,
    initial: 0.8,
    (scroll) => ListenableBuilder(
      listenable: store,
      builder: (context, _) => ListView(
        controller: scroll,
        padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const SheetTitle(Brand.name),
          _Option(
            'Liked songs',
            icon: 'heart',
            detail: store.liked.isEmpty ? 'None yet' : '${store.liked.length} saved on this phone',
            onTap: () => _showLiked(context),
          ),
          _Option(
            'Show photos',
            icon: 'photo',
            detail: store.showPhotos ? 'Photo slideshow while playing' : 'Album cover only',
            selected: store.showPhotos,
            onTap: () => store.showPhotos = !store.showPhotos,
          ),
          _Option(
            'Donate to Radio Paradise',
            icon: 'external',
            detail: 'The station runs on listener donations',
            onTap: () => _openUrl(Brand.donateUrl),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Text('Sound quality', style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final q in Quality.values)
            _Option(
              q.label,
              detail: '${q.format}, about ${q.mbPerHour} MB per hour',
              selected: store.quality == q,
              onTap: () => scope.radio.setQuality(q),
            ),
          ValueListenableBuilder(
            valueListenable: scope.radio.output,
            builder: (context, output, _) {
              final on = store.bitPerfect && store.quality == Quality.flac;
              return _Option(
                'Bit-perfect USB',
                detail: bitPerfectDetail(output, on: on),
                selected: on,
                onTap: output.supported ? () => scope.radio.setBitPerfect(!on) : null,
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Text(
              '${Brand.tagline}. Not made or endorsed by the station. Music, photos and song info come from radioparadise.com.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextButton(
                onPressed: () => showLicensePage(context: context, applicationName: Brand.name),
                child: const Text('Open source licences'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

void _showLiked(BuildContext context) {
  final store = Scope.of(context).store;
  showSheet<void>(
    context,
    initial: 0.9,
    (scroll) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final liked = store.liked;
        return ListView.builder(
          controller: scroll,
          itemCount: liked.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SheetTitle('Liked songs'),
                  if (liked.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'Tap the heart while a song plays and it shows up here.',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                ],
              );
            }
            final s = liked[i - 1];
            return SongTile(
              song: s,
              onTap: () => showDetails(context, s),
              trailing: UIconButton(
                'trash',
                label: 'Remove ${s.title}',
                size: 20,
                color: muted,
                onTap: () => store.toggleLike(s),
              ),
            );
          },
        );
      },
    ),
  );
}
