import 'package:material_ui/material_ui.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:network_cost/network_cost.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account.dart';
import '../brand.dart';
import '../comments.dart';
import '../main.dart';
import '../models.dart';
import '../player.dart';
import '../song_links.dart';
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
          _ChannelList(state: s, onPick: () => Navigator.pop(context)),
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
            _ChannelList(state: state),
        ],
      ),
    );
  }
}

class _ChannelList extends StatelessWidget {
  const _ChannelList({required this.state, this.onPick});

  final RadioState state;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final radio = Scope.of(context).radio;
    final text = MediaQuery.textScalerOf(context);
    final large = _ChannelCard.large(context);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(edge, 4, edge, 24 + MediaQuery.paddingOf(context).bottom),
      sliver: SliverGrid.builder(
        // One column on phones and in sheets, more on wide screens.
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 560,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 44 + text.scale(large ? 74 : 52),
        ),
        itemCount: state.channels.length,
        itemBuilder: (context, i) {
          final c = state.channels[i];
          return _ChannelCard(
            channel: c,
            current: c.id == state.channel?.id,
            onTap: () {
              radio.selectChannel(c);
              onPick?.call();
            },
          );
        },
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.channel, required this.current, required this.onTap});

  final Channel channel;
  final bool current;
  final VoidCallback onTap;

  /// With large text, the listeners go below, so the name keeps the full width.
  static bool large(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) > 1.4;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final large = _ChannelCard.large(context);
    final radius = BorderRadius.circular(corner);
    return Semantics(
      button: true,
      selected: current,
      child: Material(
        color: blankColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: current ? const BorderSide(color: paper, width: 2) : BorderSide.none,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ShadedBanner(channel.banner.isEmpty ? channel.image : channel.banner),
            InkWell(
              onTap: onTap,
              customBorder: RoundedRectangleBorder(borderRadius: radius),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              channel.title.replaceFirst(RegExp('^The '), '').toUpperCase(),
                              semanticsLabel: channel.title,
                              style: t.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ),
                        if (!large) ...[const SizedBox(width: 12), _Listeners(channel.listeners)],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      current ? 'On now' : channel.about,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyMedium?.copyWith(color: paper),
                    ),
                    if (large) ...[const Spacer(), _Listeners(channel.listeners)],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Listeners extends StatelessWidget {
  const _Listeners(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = _thousands(count);
    return DecoratedBox(
      decoration: BoxDecoration(color: ink.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(99)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const UIcon('user_fill', size: 14, color: Color(0xFFFF4B4B)),
            const SizedBox(width: 5),
            Text(
              text,
              semanticsLabel: '$text listening',
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: paper, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

String _thousands(int n) => '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

// Up next

void showUpNext(BuildContext context) {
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

// Song: votes, lyrics, comments and artist

enum SongTab { lyrics, comments, artist }

void showDetails(BuildContext context, Song song, {SongTab tab = SongTab.lyrics}) =>
    showSheet<void>(context, initial: 0.9, (scroll) => _Details(song: song, scroll: scroll, tab: tab));

class _Details extends StatefulWidget {
  const _Details({required this.song, required this.scroll, required this.tab});

  final Song song;
  final ScrollController scroll;
  final SongTab tab;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  Future<SongDetails>? _future;
  late SongTab _tab = widget.tab;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= Scope.of(context).api.details(widget.song.songId);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _future,
    builder: (context, snap) {
      final d = snap.data;
      return CustomScrollView(
        controller: widget.scroll,
        slivers: [
          SliverToBoxAdapter(child: _header(context, d)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            sliver: _tab == SongTab.comments
                ? _Comments(songId: widget.song.songId)
                : SliverToBoxAdapter(child: _text(context, snap)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 28, edge, 32 + MediaQuery.paddingOf(context).bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: paper),
                    onPressed: () => showShare(context, widget.song),
                    icon: const UIcon('share', size: 20),
                    label: const Text('Share or open in another app'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: paper),
                    onPressed: () => _openUrl('${Brand.songUrl}${widget.song.songId}'),
                    icon: const UIcon('external', size: 20),
                    label: const Text('Open on radioparadise.com'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _header(BuildContext context, SongDetails? d) {
    final t = Theme.of(context).textTheme;
    final song = widget.song;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(edge, 24, edge - iconInset, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(corner),
                child: NetImage(song.cover, width: 88, height: 88, cacheWidth: 264),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 88),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(song.title, style: t.headlineSmall),
                      const SizedBox(height: 4),
                      Text(song.artist, style: t.bodyMedium),
                      if (song.albumLine.isNotEmpty) Text(song.albumLine, style: t.bodyMedium),
                    ],
                  ),
                ),
              ),
              UIconButton(
                'close',
                label: 'Close',
                size: 22,
                color: muted,
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        if (d != null && d.distribution.length == 10 && d.votes > 0)
          Padding(padding: const EdgeInsets.fromLTRB(edge, 28, edge, 0), child: _Votes(d)),
        Container(
          margin: const EdgeInsets.fromLTRB(edge, 20, edge, 20),
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: hairline)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in SongTab.values)
                  _Tab(
                    switch (tab) {
                      SongTab.lyrics => 'Lyrics',
                      SongTab.comments =>
                        d == null || d.comments == 0 ? 'Comments' : 'Comments ${_thousands(d.comments)}',
                      SongTab.artist => 'Artist',
                    },
                    selected: tab == _tab,
                    onTap: () => setState(() => _tab = tab),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _text(BuildContext context, AsyncSnapshot<SongDetails> snap) {
    final t = Theme.of(context).textTheme;
    final d = snap.data;
    final lyrics = _tab == SongTab.lyrics;
    if (snap.hasError) {
      return Text(
        "Couldn't load the ${lyrics ? 'lyrics' : 'artist'}. Close this and try again.",
        style: t.bodyLarge,
      );
    }
    if (d == null) return const _Loading();
    if (lyrics) {
      return Text(
        d.lyrics.isEmpty ? 'No lyrics for this one.' : d.lyrics,
        style: d.lyrics.isEmpty ? t.bodyMedium : t.bodyLarge?.copyWith(fontSize: 18, height: 1.6),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (d.artistImage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(corner),
              child: AspectRatio(aspectRatio: 16 / 10, child: NetImage(d.artistImage, cacheWidth: 900)),
            ),
          ),
        Text(
          d.bio.isEmpty ? 'Nothing about ${widget.song.artist} yet.' : d.bio,
          style: d.bio.isEmpty ? t.bodyMedium : t.bodyLarge,
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
  );
}

class _Tab extends StatelessWidget {
  const _Tab(this.label, {required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(right: 28),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(width: 2, color: selected ? paper : Colors.transparent)),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(color: selected ? paper : muted),
          ),
        ),
      ),
    ),
  );
}

/// The average, the number of votes, and how they spread from 1 to 10.
class _Votes extends StatelessWidget {
  const _Votes(this.details);

  final SongDetails details;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final votes = details.distribution;
    final max = votes.reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);
    return Semantics(
      label: 'Rated ${details.rating} out of 10 by ${_thousands(details.votes)} listeners',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < votes.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Column(
                        children: [
                          Container(
                            height: 4 + 44 * votes[i] / max,
                            decoration: BoxDecoration(
                              color: votes[i] == max ? paper : hairline,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('${i + 1}', style: t.labelMedium),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          ConstrainedBox(
            // Large text wraps before it takes the room of the bars.
            constraints: const BoxConstraints(maxWidth: 130),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(details.rating, style: t.headlineSmall),
                Text('${_thousands(details.votes)} votes', style: t.labelMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Comments extends StatefulWidget {
  const _Comments({required this.songId});

  final String songId;

  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _items = <Comment>[];
  CommentOrder _order = CommentOrder.popular;

  /// Where the next page starts, null at the end.
  int? _next = 0;
  bool _busy = false;
  bool _failed = false;

  /// Counts the orders picked, so a late answer to an earlier one is ignored.
  int _pick = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items.isEmpty) _more();
  }

  Future<void> _more() async {
    final offset = _next;
    if (_busy || offset == null) return;
    _busy = true;
    final pick = _pick;
    CommentPage? page;
    try {
      page = await Scope.of(context).api.comments(widget.songId, order: _order, offset: offset);
    } catch (_) {
      // Shown below, with a way to try again.
    }
    if (!mounted || pick != _pick) return;
    setState(() {
      _busy = false;
      _failed = page == null;
      if (page == null) return;
      // New comments can shift the pages, so the same one may come twice.
      final known = {for (final c in _items) c.id};
      _items.addAll(page.comments.where((c) => !known.contains(c.id)));
      _next = page.nextOffset;
    });
  }

  void _sort(CommentOrder order) {
    if (order == _order) return;
    setState(() {
      _order = order;
      _pick++;
      _items.clear();
      _next = 0;
      _busy = false;
      _failed = false;
    });
    _more();
  }

  void _retry() {
    setState(() => _failed = false);
    _more();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (_items.isEmpty && _next == null) {
      return SliverToBoxAdapter(child: Text('No comments on this one yet.', style: t.bodyMedium));
    }
    return SliverList.builder(
      itemCount: _items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton(
              tooltip: 'Sort comments',
              initialValue: _order,
              onSelected: _sort,
              itemBuilder: (_) => [
                for (final o in CommentOrder.values)
                  PopupMenuItem(
                    value: o,
                    child: Text(o.label, style: t.titleMedium),
                  ),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text(_order.label, style: t.labelMedium)),
                    const SizedBox(width: 4),
                    UIcon('chevron_down', size: 16, color: muted),
                  ],
                ),
              ),
            ),
          );
        }
        if (i <= _items.length) return _CommentView(_items[i - 1], first: i == 1);
        if (_next == null) return const SizedBox.shrink();
        if (_failed) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Couldn't load the comments.", style: t.bodyLarge),
                const SizedBox(height: 12),
                FilledButton(onPressed: _retry, child: const Text('Try again')),
              ],
            ),
          );
        }
        // Built only when scrolled near, which is the time to load more.
        _more();
        return const _Loading();
      },
    );
  }
}

class _CommentView extends StatelessWidget {
  const _CommentView(this.comment, {required this.first});

  final Comment comment;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = comment;
    return Container(
      padding: EdgeInsets.only(top: first ? 4 : 20, bottom: 20),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: hairline)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: c.author,
              style: t.titleMedium,
              children: [TextSpan(text: '   ${c.age}', style: t.labelMedium)],
            ),
          ),
          for (final b in c.body)
            Padding(
              padding: EdgeInsets.only(top: 8, left: 12.0 * (b.depth - 1).clamp(0, 3)),
              child: b.depth == 0
                  ? Text.rich(_spans(b, t.bodyLarge))
                  : Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: paper.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(corner),
                      ),
                      child: Text.rich(_spans(b, t.bodyMedium)),
                    ),
            ),
          const SizedBox(height: 10),
          Semantics(
            label: '${c.up} up, ${c.down} down',
            excludeSemantics: true,
            child: Row(
              children: [
                UIcon('thumbs_up', size: 16, color: muted),
                const SizedBox(width: 6),
                Text('${c.up}', style: t.labelMedium),
                const SizedBox(width: 18),
                UIcon('thumbs_down', size: 16, color: muted),
                const SizedBox(width: 6),
                Text('${c.down}', style: t.labelMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static TextSpan _spans(CommentBlock b, TextStyle? style) => TextSpan(
    style: style,
    children: [
      for (final r in b.runs)
        if (r.emoji.isNotEmpty)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Image(
              image: CachedNetworkImageProvider(r.emoji),
              semanticLabel: r.text,
              errorBuilder: (_, _, _) => Text(':${r.text}:', style: style),
            ),
          )
        else
          TextSpan(
            text: r.text,
            style: TextStyle(
              fontWeight: r.bold ? FontWeight.w600 : null,
              fontStyle: r.italic ? FontStyle.italic : null,
            ),
          ),
    ],
  );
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
  const _Option(
    this.title, {
    this.detail,
    this.selected = false,
    this.icon,
    this.picture,
    required this.onTap,
  });

  final String title;
  final String? detail;
  final bool selected;
  final String? icon;

  /// Another app's icon, shown in place of [icon].
  final Uint8List? picture;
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
              if (picture != null) ...[
                Image.memory(picture!, width: 28, height: 28, gaplessPlayback: true),
                // Lines the names up with the options that have an icon.
                const SizedBox(width: 10),
              ] else if (icon != null) ...[
                UIcon(icon!, size: 22),
                const SizedBox(width: 16),
              ],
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

/// What Auto plays, and on what connection.
String autoDetail(NetworkCost n) {
  final q = qualityFor(null, n);
  final where = n.restricted
      ? 'Data Saver is on'
      : n.roaming
      ? 'roaming'
      : n.metered
      ? 'on mobile data or a hotspot'
      : 'on Wi-Fi';
  return '${q.format} now, $where. Lower on mobile data, lowest when roaming. Never lossless';
}

void showMenuSheet(BuildContext context) {
  final scope = Scope.of(context);
  final Scope(:store, :account) = scope;
  scope.radio.refreshOutput();
  showSheet<void>(
    context,
    initial: 0.8,
    (scroll) => ListenableBuilder(
      listenable: Listenable.merge([store, account, scope.radio.network]),
      builder: (context, _) => ListView(
        controller: scroll,
        padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const SheetTitle(Brand.name),
          _Option(
            'Liked songs',
            icon: 'heart',
            detail: store.liked.isEmpty
                ? 'None yet'
                : '${store.liked.length} saved ${account.signedIn ? 'in your account' : 'on this phone'}',
            onTap: () => _showLiked(context),
          ),
          _Option(
            'Radio Paradise account',
            icon: 'user',
            detail: switch (account) {
              Account(expired: true) => 'Sign in again to keep saving your likes',
              Account(signedIn: true) => 'Signed in as ${account.username}',
              _ => 'Sign in to save your likes there',
            },
            onTap: () => _showAccount(context),
          ),
          _Option(
            'Show photos',
            icon: 'photo',
            detail: !store.showPhotos
                ? 'Album cover only'
                : scope.radio.savesData
                ? 'Paused to save data'
                : 'Photo slideshow while playing',
            selected: store.showPhotos,
            onTap: () => store.showPhotos = !store.showPhotos,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Text('Sound quality', style: Theme.of(context).textTheme.titleLarge),
          ),
          if (scope.radio.network.value.restricted)
            _Option(
              'Data Saver is on',
              detail:
                  'Your phone asks apps to use less data, so music plays at ${Quality.saver.format} and photos are '
                  'off. Tap to give this app unrestricted data',
              onTap: scope.radio.openDataSettings,
            ),
          _Option(
            'Auto',
            detail: autoDetail(scope.radio.network.value),
            selected: store.quality == null,
            onTap: () => scope.radio.setQuality(null),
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
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Text('Mobile data', style: Theme.of(context).textTheme.titleLarge),
          ),
          _Option(
            "Don't play while roaming",
            detail: store.noRoaming
                ? 'On. Music stops when your phone is roaming'
                : 'Off. Music goes on when your phone is roaming',
            selected: store.noRoaming,
            onTap: () => scope.radio.setNoRoaming(!store.noRoaming),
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
              child: Wrap(
                children: [
                  TextButton(
                    onPressed: () => _openUrl(Brand.privacyUrl),
                    child: const Text('Privacy policy'),
                  ),
                  TextButton(
                    onPressed: () => showLicensePage(context: context, applicationName: Brand.name),
                    child: const Text('Open source licences'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

void _showLiked(BuildContext context) {
  final Scope(:store, :account) = Scope.of(context);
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
                onTap: () => account.toggleLike(s),
              ),
            );
          },
        );
      },
    ),
  );
}

// Share

void showShare(BuildContext context, Song song) =>
    showSheet<void>(context, initial: 0.6, (scroll) => _Share(song: song, scroll: scroll));

class _Share extends StatefulWidget {
  const _Share({required this.song, required this.scroll});

  final Song song;
  final ScrollController scroll;

  @override
  State<_Share> createState() => _ShareState();
}

class _ShareState extends State<_Share> {
  late final _store = Scope.of(context).store;
  late final _apps = SongLinks.musicApps().then((apps) => SongLinks.mostUsedFirst(apps, _store.appOpens));
  String? _failed;

  Future<void> _open(MusicApp app) async {
    final opened = await SongLinks.openIn(app, widget.song);
    if (opened) _store.countAppOpen(app.package);
    if (!mounted) return;
    opened ? Navigator.pop(context) : setState(() => _failed = app.name);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final song = widget.song;
    return FutureBuilder(
      future: _apps,
      builder: (context, snap) {
        final apps = snap.data ?? const <MusicApp>[];
        return ListView(
          controller: widget.scroll,
          padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            SheetTitle(song.title),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(song.artist, style: t.bodyLarge),
            ),
            _Option(
              'Share song',
              icon: 'share',
              detail: 'Title, artist, album and a link',
              onTap: () async {
                await SongLinks.share(song);
                if (context.mounted) Navigator.pop(context);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Text('Open in', style: t.titleLarge),
            ),
            for (final app in apps) _Option(app.name, picture: app.icon, onTap: () => _open(app)),
            if (_failed != null || (apps.isEmpty && snap.connectionState == ConnectionState.done))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                child: Text(
                  _failed != null
                      ? "Couldn't open $_failed."
                      : 'Music apps such as Spotify, TIDAL or Qobuz show up here once they are installed.',
                  style: t.bodyMedium,
                ),
              ),
          ],
        );
      },
    );
  }
}

// Account

void _showAccount(BuildContext context) =>
    showSheet<void>(context, initial: 0.9, (scroll) => _AccountSheet(scroll: scroll));

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.scroll});

  final ScrollController scroll;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty || _password.text.isEmpty) {
      return setState(() => _error = 'Fill in your username and password.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final ok = await Scope.of(context).account.signIn(name, _password.text);
      if (!ok) error = "That username and password don't match.";
    } catch (_) {
      error = "Couldn't reach Radio Paradise. Check your connection and try again.";
    }
    if (!mounted) return;
    if (error == null) {
      _password.clear();
      TextInput.finishAutofillContext();
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = Scope.of(context).account;
    final t = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) => ListView(
        controller: widget.scroll,
        padding: EdgeInsets.only(bottom: 24 + media.padding.bottom + media.viewInsets.bottom),
        children: [
          const SheetTitle('Radio Paradise account'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: account.signedIn && !account.expired
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Signed in as ${account.username}', style: t.bodyLarge),
                      const SizedBox(height: 8),
                      Text(_likesNote, style: t.bodyMedium),
                      const SizedBox(height: 24),
                      OutlinedButton(onPressed: account.signOut, child: const Text('Sign out')),
                    ],
                  )
                : AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.expired
                              ? 'The station signed you out. Sign in again to keep saving your likes.'
                              : 'Sign in to save the songs you like in your account.',
                          style: t.bodyLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(_likesNote, style: t.bodyMedium),
                        const SizedBox(height: 24),
                        TextField(
                          controller: _name,
                          autofillHints: const [AutofillHints.username],
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _password,
                          autofillHints: const [AutofillHints.password],
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _signIn(),
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 16),
                          Text(_error!, style: t.titleMedium),
                        ],
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _busy ? null : _signIn,
                          child: Text(_busy ? 'Signing in…' : 'Sign in'),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Your password goes only to radioparadise.com and is not kept on this phone.',
                          style: t.bodyMedium,
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  static const _likesNote =
      'The station saves songs as ratings, so a like counts as an ${Account.likeRating} out of 10. '
      'A higher rating you gave a song before stays as it is.';
}
