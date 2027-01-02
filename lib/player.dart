import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:network_cost/network_cost.dart';

import 'api.dart';
import 'models.dart';
import 'song_server.dart';
import 'song_server_isolate.dart';
import 'store.dart';

/// What to play on this connection. Data Saver wins over the listener's [choice], because Android has
/// its own switch to exempt an app. Auto never picks lossless.
Quality qualityFor(Quality? choice, NetworkCost network) {
  if (network.restricted) return Quality.saver;
  if (choice != null) return choice;
  if (network.roaming) return Quality.saver;
  return network.metered ? Quality.standard : Quality.high;
}

enum SleepMode { off, timed, endOfSong }

/// What the UI needs to draw, besides the position.
@immutable
class RadioState {
  const RadioState({
    this.channels = const [],
    this.channel,
    this.songs = const [],
    this.index = 0,
    this.playing = false,
    this.loading = false,
    this.isStream = false,
    this.error,
    this.sleep = SleepMode.off,
    this.sleepAt,
  });

  final List<Channel> channels;
  final Channel? channel;
  final List<Song> songs;
  final int index;
  final bool playing;
  final bool loading;

  /// True when the channel is a plain live stream without skipping.
  final bool isStream;
  final String? error;
  final SleepMode sleep;
  final DateTime? sleepAt;

  Song? get song => index < songs.length ? songs[index] : null;

  /// Positions in [songs] of what comes next, without announcements.
  List<int> get upcomingIndexes => [
    for (var i = index + 1; i < songs.length; i++)
      if (!songs[i].isPromo) i,
  ];

  Iterable<Song> get upcoming => upcomingIndexes.map((i) => songs[i]);

  RadioState copyWith({
    List<Channel>? channels,
    Channel? channel,
    List<Song>? songs,
    int? index,
    bool? playing,
    bool? loading,
    bool? isStream,
    String? Function()? error,
    SleepMode? sleep,
    DateTime? Function()? sleepAt,
  }) => RadioState(
    channels: channels ?? this.channels,
    channel: channel ?? this.channel,
    songs: songs ?? this.songs,
    index: index ?? this.index,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    isStream: isStream ?? this.isStream,
    error: error == null ? this.error : error(),
    sleep: sleep ?? this.sleep,
    sleepAt: sleepAt == null ? this.sleepAt : sleepAt(),
  );
}

class RadioHandler extends BaseAudioHandler {
  RadioHandler(
    this._api,
    this._store, {
    AudioPlayer? player,
    BitPerfect? usb,
    SongSource? server,
    NetworkMonitor? monitor,
    void Function(Song)? onLike,
    @visibleForTesting this.second = const Duration(seconds: 1),
    @visibleForTesting this.now = DateTime.now,
  }) : _usb = usb ?? BitPerfect(),
       _server = server ?? SongServerIsolate(),
       _monitor = monitor ?? NetworkMonitor(),
       _onLike = onLike ?? _store.toggleLike,
       _player =
           player ??
           AudioPlayer(
             // Ride out short signal losses.
             audioLoadConfiguration: const AudioLoadConfiguration(
               androidLoadControl: AndroidLoadControl(
                 minBufferDuration: Duration(seconds: 60),
                 maxBufferDuration: Duration(minutes: 2),
                 // Start as soon as there is something to play. The default waits for 2.5 s.
                 bufferForPlaybackDuration: Duration(milliseconds: 500),
               ),
             ),
           ) {
    _player.playbackEventStream.listen((_) => _broadcast(), onError: (_) {});
    _player.playingStream.listen((_) => _broadcast());
    _player.processingStateStream.listen(_onProcessingState);
    _player.currentIndexStream.listen(_onIndex);
    _player.errorStream.listen((_) => _recover());
    _usb.onChanged = _onOutput;
    _monitor.onChanged = _onNetwork;
    // Keeps the heart in the notification right.
    _store.addListener(_broadcast);
  }

  /// The API marks a playlist as good for 45 minutes.
  static const _staleAfter = Duration(minutes: 45);
  static const _maxAttempts = 6;
  static const _roamingMessage = "You're roaming. To listen anyway, allow it in the menu.";
  static const _like = 'like';

  /// How many songs ahead start instantly.
  static const _prepared = 3;

  /// Tests shrink the waits and move the clock.
  final Duration second;
  final DateTime Function() now;

  final RadioApi _api;
  final Store _store;
  final AudioPlayer _player;
  final BitPerfect _usb;
  final SongSource _server;
  final NetworkMonitor _monitor;
  final void Function(Song) _onLike;

  final state = ValueNotifier(const RadioState());

  /// Where the sound goes.
  final output = ValueNotifier(const AudioOutput());

  /// What the connection costs.
  final network = ValueNotifier(const NetworkCost());

  /// The quality for this connection.
  Quality get quality => qualityFor(_store.quality, network.value);

  /// Photos use more data than the lowest quality, so they stay off then.
  bool get savesData => network.value.restricted || network.value.roaming;

  bool get _blocked => _store.noRoaming && network.value.roaming;

  /// The quality of the songs still to come.
  Quality _queued = Quality.high;
  bool _reloadOnPlay = false;

  /// The load under way should end in music.
  bool _autoplay = false;

  /// Roaming stopped the music. The notification stays, to start again from.
  bool _held = false;

  /// Songs are being replaced in the player.
  Future<void>? _swapping;

  int _generation = 0;
  bool _sourcesReady = false;
  bool _recovering = false;
  bool _extending = false;
  int _attempts = 0;
  int _jumps = 0;
  DateTime _freshAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _streamPoll;
  Timer? _sleepTimer;

  Stream<Duration> get position => _player.positionStream;
  Duration get currentPosition => _player.position;

  void _set(RadioState s) => state.value = s;

  /// Done when the channels from last time are known. A car can ask for music before that.
  Future<void>? _starting;

  Future<void> init() async {
    await (_starting = _start());
    await refreshChannels();
    _restoreLastChannel();
  }

  Future<void> _start() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    network.value = await _monitor.status();
    _set(state.value.copyWith(channels: _store.cachedChannels));
    _restoreLastChannel();
  }

  Future<List<Channel>> _knownChannels() async {
    await _starting;
    if (state.value.channels.isEmpty) await refreshChannels();
    return state.value.channels;
  }

  void _restoreLastChannel() {
    if (state.value.channel != null) return;
    for (final c in state.value.channels) {
      if (c.id == _store.lastChannel) unawaited(_load(c, autoplay: false));
    }
  }

  Future<void> refreshChannels() async {
    try {
      final list = await _api.channels();
      _store.cachedChannels = list;
      _set(state.value.copyWith(channels: list, error: () => null));
    } catch (_) {
      if (state.value.channels.isEmpty) {
        _set(state.value.copyWith(error: () => "Can't reach Radio Paradise. Check your connection."));
        _broadcast();
      }
    }
  }

  Future<void> selectChannel(Channel c) async {
    final s = state.value;
    if (s.channel?.id == c.id && s.songs.isNotEmpty) {
      if (!s.playing) await play();
      return;
    }
    await _load(c, autoplay: true);
  }

  /// Jumps back to what is on air right now.
  Future<void> goLive() async {
    final c = state.value.channel;
    if (c != null) await _load(c, autoplay: true);
  }

  /// Null for Auto.
  Future<void> setQuality(Quality? q) async {
    if (q == _store.quality) return;
    _store.quality = q;
    if (quality != _queued) await _reload();
  }

  /// Continues with the same song in the new quality.
  Future<void> _reload() async {
    final s = state.value;
    final c = s.channel;
    // A channel with its own stream has one quality.
    if (c == null || c.streamUrl.isNotEmpty) return;
    if (!_sourcesReady) {
      if (_autoplay && s.loading) await _load(c, autoplay: true);
      return;
    }
    if (!_player.playing) {
      _reloadOnPlay = true;
      return;
    }
    await _loadSameSong(c);
  }

  Future<void> _loadSameSong(Channel c) {
    final s = state.value;
    final song = s.isStream ? null : s.song;
    return _load(
      c,
      autoplay: true,
      afterEvent: song == null ? null : song.eventId - 1,
      startAt: _player.position,
    );
  }

  Future<void> setNoRoaming(bool on) async {
    _store.noRoaming = on;
    _onNetwork(network.value);
  }

  Future<void> openDataSettings() => _monitor.openDataSettings();

  void _onNetwork(NetworkCost n) {
    network.value = n;
    final s = state.value;
    if (_blocked) {
      if (_sourcesReady || (_autoplay && s.loading)) unawaited(_block());
      return;
    }
    if (s.error == _roamingMessage) _set(s.copyWith(error: () => null));
    if (quality == _queued) return;
    final lower = quality.code < _queued.code;
    if (!_sourcesReady || (lower && (s.isStream || quality == Quality.saver))) {
      unawaited(_reload());
    } else {
      // Not worth an interruption: this song ends as it began, the next ones follow the connection.
      unawaited(_extendIfNeeded());
    }
  }

  /// Stops the music and the downloads. Pausing would keep filling the buffer.
  Future<void> _block() async {
    _generation++;
    _streamPoll?.cancel();
    _recovering = false;
    _sourcesReady = false;
    _autoplay = false;
    _held = true;
    _set(state.value.copyWith(loading: false, error: () => _roamingMessage));
    await _player.stop();
    _broadcast();
  }

  /// True when the player decodes the station's original FLAC.
  bool get _lossless => quality == Quality.flac && (state.value.channel?.streamUrl.isEmpty ?? false);

  Future<void> refreshOutput() async => output.value = await _usb.output();

  /// Bit-perfect only makes sense with lossless, so turning it on selects that.
  Future<void> setBitPerfect(bool on) async {
    _store.bitPerfect = on;
    if (on && _store.quality != Quality.flac) return setQuality(Quality.flac);
    await _updateOutput();
  }

  Future<void> _updateOutput() async {
    final before = output.value.active;
    await _applyOutput();
    if (output.value.active != before) await _reopenOutput();
  }

  Future<void> _applyOutput() async => output.value = await _usb.request(_store.bitPerfect && _lossless);

  void _onOutput(AudioOutput o) {
    final before = output.value.active;
    output.value = o;
    if (o.active != before) unawaited(_reopenOutput());
  }

  /// Android picks the output path when playback opens, so open it again.
  Future<void> _reopenOutput() async {
    if (!_sourcesReady) return;
    if (!state.value.isStream) return _player.seek(_player.position);
    if (_player.playing) await goLive();
  }

  Future<void> _load(Channel c, {required bool autoplay, int? afterEvent, Duration? startAt}) async {
    final generation = ++_generation;
    bool cancelled() => generation != _generation;

    _streamPoll?.cancel();
    _sourcesReady = false;
    _recovering = false;
    _reloadOnPlay = false;
    _autoplay = autoplay;
    _held = false;
    final q = _queued = quality;
    _store.lastChannel = c.id;
    final sameChannel = state.value.channel?.id == c.id;
    _set(
      state.value.copyWith(
        channel: c,
        songs: sameChannel ? null : const [],
        index: sameChannel ? null : 0,
        isStream: false,
        loading: true,
        error: () => null,
      ),
    );
    if (!sameChannel) await _player.pause();
    if (cancelled()) return;
    if (autoplay && _blocked) return _block();

    try {
      final list = c.streamUrl.isNotEmpty
          ? const Playlist([], 0, Duration.zero)
          : await _api.playlist(c, q, afterEvent: afterEvent);
      if (cancelled()) return;
      _freshAt = now();

      if (list.songs.isEmpty) {
        await _loadStream(c, generation, autoplay);
        return;
      }

      final keepPosition =
          afterEvent != null && startAt != null && list.songs.first.eventId == afterEvent + 1;
      final index = keepPosition ? 0 : list.startIndex;
      final start = keepPosition ? startAt : list.startPosition;
      _set(state.value.copyWith(songs: list.songs, index: index, loading: autoplay));
      _publishSong();
      if (!autoplay) return;
      await _open(list.songs, index, start, generation);
    } catch (_) {
      if (cancelled()) return;
      if (autoplay) {
        await _recover();
      } else {
        _set(state.value.copyWith(loading: false));
      }
    }
  }

  Future<void> _open(List<Song> songs, int index, Duration start, int generation) async {
    await _applyOutput();
    if (generation != _generation) return;
    _server.clear();
    final sources = await _sources(songs);
    if (generation != _generation) return;
    await _player.setAudioSources(sources, initialIndex: index, initialPosition: start);
    if (generation != _generation) return;
    _sourcesReady = true;
    unawaited(_player.play());
    if (_player.processingState == ProcessingState.ready) _prepareNext();
    unawaited(_extendIfNeeded());
  }

  Future<List<AudioSource>> _sources(List<Song> songs) async => [
    for (final uri in await _server.addresses([for (final s in songs) Uri.parse(s.url)]))
      AudioSource.uri(uri),
  ];

  /// Gets the first seconds of the next songs, and keeps those of the last few
  /// for going back.
  void _prepareNext() {
    final s = state.value;
    if (!_sourcesReady || s.isStream) return;
    Uri url(Song x) => Uri.parse(x.url);
    _server.prepare(
      s.songs.skip(s.index + 1).where((x) => x.canSkipTo).take(_prepared).map(url).toList(),
      bytes: _queued.startBytes,
      keep: s.songs.take(s.index + 1).skip(s.index < 2 ? 0 : s.index - 2).map(url),
    );
  }

  Future<void> _loadStream(Channel c, int generation, bool autoplay) async {
    final live = Song(eventId: 0, songId: '', title: c.title, artist: 'Live stream', cover: c.image);
    _set(state.value.copyWith(songs: [live], index: 0, isStream: true, loading: autoplay));
    _publishSong();
    unawaited(_pollStream(c, generation));
    _streamPoll = Timer.periodic(const Duration(seconds: 25), (_) => _pollStream(c, generation));
    if (!autoplay) return;
    await _applyOutput();
    if (generation != _generation) return;
    await _player.setAudioSource(AudioSource.uri(Uri.parse(c.liveUrl(_queued))));
    if (generation != _generation) return;
    _sourcesReady = true;
    unawaited(_player.play());
  }

  Future<void> _pollStream(Channel c, int generation) async {
    try {
      final song = await _api.nowPlaying(c);
      if (song == null || generation != _generation) return;
      if (song.title == state.value.song?.title) return;
      _set(state.value.copyWith(songs: [song], index: 0));
      _publishSong();
    } catch (_) {
      // Song info is optional on live streams.
    }
  }

  /// Keeps the queue topped up so playback never runs out, and in the right quality for the connection.
  Future<void> _extendIfNeeded() async {
    final s = state.value;
    final c = s.channel;
    if (_extending || _recovering || !_sourcesReady || s.isStream || c == null || s.songs.isEmpty) return;
    final q = quality;
    final replace = q != _queued;
    if (!replace && s.index < s.songs.length - 4) return;
    _extending = true;
    final generation = _generation;
    var moved = false;
    try {
      final from = replace ? s.songs[s.index] : s.songs.last;
      final more = await _api.playlist(c, q, afterEvent: from.eventId);
      if (generation != _generation) return;
      if (replace) {
        final rest = more.songs.where((x) => x.eventId > from.eventId).toList();
        if (rest.isEmpty) return;
        final sources = await _sources(rest);
        if (generation != _generation || _recovering) return;
        moved = state.value.index != s.index || _jumps > 0;
        if (moved) return;
        await (_swapping = _swap(s.index + 1, rest, sources, q));
        return;
      }
      final known = {for (final x in state.value.songs) x.eventId};
      final fresh = more.songs.where((x) => !known.contains(x.eventId)).toList();
      if (fresh.isEmpty) return;
      final sources = await _sources(fresh);
      if (generation != _generation) return;
      _set(state.value.copyWith(songs: [...state.value.songs, ...fresh]));
      await _player.addAudioSources(sources);
      _prepareNext();
      _freshAt = now();
      _publishQueue();
    } catch (_) {
      // Tried again on the next song.
    } finally {
      _extending = false;
      // A skip came in between. Once more, from the song that plays now.
      if (moved) unawaited(_extendIfNeeded());
    }
  }

  /// Replaces the songs from [start] on. What plays now is not touched.
  Future<void> _swap(int start, List<Song> songs, List<AudioSource> sources, Quality q) async {
    _queued = q;
    _freshAt = now();
    _set(state.value.copyWith(songs: [...state.value.songs.take(start), ...songs]));
    _publishQueue();
    try {
      final end = _player.audioSources.length;
      if (start < end) await _player.removeAudioSourceRange(start, end);
      await _player.addAudioSources(sources);
    } finally {
      _swapping = null;
    }
    _prepareNext();
    await _updateOutput();
  }

  void _onIndex(int? i) {
    // While quick taps are still being worked off, the player reports songs already left behind.
    if (i == null || !_sourcesReady || _jumps > 0 || state.value.isStream) return;
    if (i == state.value.index || i >= state.value.songs.length) return;
    _show(i);
    if (state.value.sleep == SleepMode.endOfSong) {
      setSleep(SleepMode.off);
      pause();
    }
  }

  void _show(int i) {
    _set(state.value.copyWith(index: i));
    _publishSong();
    _prepareNext();
    unawaited(_extendIfNeeded());
  }

  /// Shows the new song at once, without waiting for the player to get there.
  Future<void> _jump(int i) async {
    if (i != state.value.index) _show(i);
    _jumps++;
    try {
      await _swapping;
      await _player.seek(Duration.zero, index: i);
    } finally {
      _jumps--;
    }
    _onIndex(_player.currentIndex);
  }

  void _onProcessingState(ProcessingState p) {
    if (p == ProcessingState.ready) {
      _attempts = 0;
      // Not earlier, so it never slows down the song that is loading.
      _prepareNext();
      if (state.value.error != null) _set(state.value.copyWith(error: () => null));
    }
    if (p == ProcessingState.completed && _sourcesReady && _player.playing) goLive();
    _broadcast();
  }

  /// Reopens playback after a network drop or a bad file, with growing pauses.
  Future<void> _recover() async {
    if (_recovering) return;
    final s = state.value;
    final c = s.channel;
    if (c == null) return;
    _recovering = true;
    final generation = _generation;
    final position = _player.position;
    final resumable = _sourcesReady && s.song != null && !s.isStream;

    if (++_attempts > _maxAttempts) {
      _attempts = 0;
      _recovering = false;
      _sourcesReady = false;
      await _player.pause();
      _set(
        state.value.copyWith(loading: false, error: () => 'Lost the connection. Press play to try again.'),
      );
      _broadcast();
      return;
    }

    _set(state.value.copyWith(loading: true, error: () => 'Reconnecting…'));
    await Future<void>.delayed(second * (1 << _attempts));
    if (generation != _generation) return;
    _recovering = false;
    // First keep the listener's place; if that keeps failing, go back to live.
    if (resumable && _attempts <= 3) {
      try {
        final current = state.value;
        await _open(current.songs, current.index, position, generation);
      } catch (_) {
        if (generation == _generation) await _recover();
      }
    } else {
      final attempts = _attempts;
      await _load(c, autoplay: true);
      _attempts = _attempts == 0 ? 0 : attempts;
    }
  }

  // Transport controls, also used by the notification, headsets and the car.

  @override
  Future<void> play() async {
    if (state.value.channel == null) {
      final channels = await _knownChannels();
      if (channels.isEmpty) return;
      if (state.value.channel == null) return selectChannel(channels.first);
    }
    final s = state.value;
    final stale = now().difference(_freshAt) > _staleAfter;
    if (!_sourcesReady || s.isStream || stale) return goLive();
    if (_reloadOnPlay && quality != _queued) return _loadSameSong(s.channel!);
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    // A pause also cancels a pending reconnect or channel change.
    if (_recovering || (state.value.loading && !_sourcesReady)) {
      _generation++;
      _recovering = false;
      _set(state.value.copyWith(loading: false, error: () => null));
    }
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    setSleep(SleepMode.off);
    _streamPoll?.cancel();
    _generation++;
    _recovering = false;
    _sourcesReady = false;
    _autoplay = false;
    _held = false;
    await _player.stop();
    await _server.close();
    // Hand the DAC back to other apps.
    output.value = await _usb.request(false);
    _set(state.value.copyWith(loading: false, error: () => null));
    await super.stop();
  }

  @override
  Future<void> skipToNext() => skipToIndex(state.value.index + 1);

  /// Moves to the first song at or after [from] that allows it.
  Future<void> skipToIndex(int from) async {
    if (state.value.isStream) return;
    if (!_sourcesReady) {
      await play();
      return;
    }
    for (var i = from; i < state.value.songs.length; i++) {
      if (!state.value.songs[i].canSkipTo) continue;
      await _jump(i);
      if (!_player.playing) unawaited(_player.play());
      return;
    }
    await goLive();
  }

  @override
  Future<void> skipToPrevious() async {
    if (state.value.isStream || !_sourcesReady) return;
    final i = state.value.index;
    if (_player.position > const Duration(seconds: 5)) {
      return _player.seek(Duration.zero);
    }
    for (var p = i - 1; p >= 0; p--) {
      if (state.value.songs[p].canSkipTo) return _jump(p);
    }
    await _player.seek(Duration.zero);
  }

  @override
  Future<void> skipToQueueItem(int index) => skipToIndex(index);

  @override
  Future<void> seek(Duration position) async {
    if (state.value.isStream || !_sourcesReady) return;
    await _player.seek(position);
  }

  /// The heart in the notification, on the lock screen and in the car.
  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    final song = state.value.song;
    if (name == _like && song != null && song.hasDetails) _onLike(song);
  }

  void setSleep(SleepMode mode, [Duration? after]) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final at = mode == SleepMode.timed && after != null ? DateTime.now().add(after) : null;
    _set(state.value.copyWith(sleep: mode, sleepAt: () => at));
    if (at != null) _sleepTimer = Timer(after!, _fadeOut);
  }

  Future<void> _fadeOut() async {
    // Bit-perfect output has no volume control to fade with.
    for (
      var i = output.value.active ? -1 : 19;
      i >= 0 && _player.playing && state.value.sleep == SleepMode.timed;
      i--
    ) {
      await _player.setVolume(i / 20);
      await Future<void>.delayed(second * 0.4);
    }
    // Leave playback alone if the timer was cancelled during the fade.
    if (state.value.sleep == SleepMode.timed) {
      await pause();
      setSleep(SleepMode.off);
    }
    await _player.setVolume(1);
  }

  // Android Auto: the channel list, and "play ... on Radio Paradise" by voice.

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    if (parentMediaId != AudioService.browsableRootId) return const [];
    return [
      for (final c in await _knownChannels())
        MediaItem(
          id: c.id,
          title: c.title,
          artist: c.about.isEmpty ? null : c.about,
          artUri: c.carImage,
          playable: true,
        ),
    ];
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    for (final c in await _knownChannels()) {
      if (c.id == mediaId) return selectChannel(c);
    }
  }

  /// A request that names no channel, such as "play some music", goes on with the last one.
  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    final c = channelNamed(query, await _knownChannels());
    if (c != null) return selectChannel(c);
    if (!state.value.playing) await play();
  }

  MediaItem _item(Song s) => MediaItem(
    id: '${s.eventId}',
    title: s.title.isEmpty ? (state.value.channel?.title ?? '') : s.title,
    artist: s.artist,
    album: s.album.isEmpty ? state.value.channel?.title : s.album,
    duration: s.duration == Duration.zero ? null : s.duration,
    artUri: s.cover.isEmpty ? null : Uri.parse(s.cover),
  );

  void _publishSong() {
    final song = state.value.song;
    if (song != null) mediaItem.add(_item(song));
    _publishQueue();
    _broadcast();
  }

  void _publishQueue() => queue.add([for (final s in state.value.songs) _item(s)]);

  void _broadcast() {
    final p = _player.processingState;
    final busy = p == ProcessingState.loading || p == ProcessingState.buffering;
    final playing = _player.playing;
    final s = state.value;
    final loading = (playing && busy) || _recovering || (s.loading && !_sourcesReady);
    if (s.playing != playing || s.loading != loading) {
      _set(s.copyWith(playing: playing, loading: loading));
    }
    final song = s.song;
    final liked = song != null && _store.isLiked(song);
    final next = PlaybackState(
      controls: [
        if (!s.isStream) MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        if (!s.isStream) MediaControl.skipToNext,
        if (song != null && song.hasDetails)
          MediaControl.custom(
            androidIcon: liked ? 'drawable/ic_liked' : 'drawable/ic_like',
            label: liked ? 'Remove from liked songs' : 'Like this song',
            name: _like,
          ),
      ],
      androidCompactActionIndices: s.isStream ? const [0] : const [0, 1, 2],
      systemActions: s.isStream ? const {} : const {MediaAction.seek},
      processingState: switch (p) {
        ProcessingState.idle when _held => AudioProcessingState.ready,
        ProcessingState.idle =>
          s.channel == null || !loading ? AudioProcessingState.idle : AudioProcessingState.loading,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.ready,
      },
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: s.index,
      // A car shows this. Reconnecting is not worth a message there.
      errorCode: s.error == null || _recovering ? null : 1,
      errorMessage: _recovering ? null : s.error,
    );

    // The player reports many times a second. The system works out the position
    // by itself, so only tell it about real changes.
    final last = playbackState.value;
    final jumped = (next.updatePosition - last.position).abs() > const Duration(seconds: 1);
    final same =
        !jumped &&
        next.playing == last.playing &&
        next.processingState == last.processingState &&
        next.queueIndex == last.queueIndex &&
        next.errorMessage == last.errorMessage &&
        listEquals(next.controls, last.controls);
    if (!same) playbackState.add(next);
  }
}
