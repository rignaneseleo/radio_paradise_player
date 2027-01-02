import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:network_cost/network_cost.dart';
import 'package:radio_paradise_player/api.dart';
import 'package:radio_paradise_player/models.dart';
import 'package:radio_paradise_player/player.dart';
import 'package:radio_paradise_player/song_server.dart';
import 'package:radio_paradise_player/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const main0 = Channel(id: '0', title: 'Main', streamName: 'main-mix');
const rock = Channel(id: '2', title: 'Rock', streamName: 'rock');
const sanctuary = Channel(id: '11', title: 'Sanctuary', streamName: 's', streamUrl: 'https://x/s');

/// Stands in for ExoPlayer.
class FakePlatform extends JustAudioPlatform {
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest request) async =>
      DisposeAllPlayersResponse();

  late FakePlayer player;
  int inits = 0;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    inits++;
    return player = FakePlayer(request.id);
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest request) async => DisposePlayerResponse();
}

class FakePlayer extends AudioPlayerPlatform {
  FakePlayer(super.id);

  final events = StreamController<PlaybackEventMessage>.broadcast();
  int loads = 0;
  int added = 0;
  int seeks = 0;
  final removed = <(int, int)>[];
  bool playing = false;
  bool failLoads = false;
  double volume = 1;
  double lowestVolume = 1;
  int index = 0;
  Duration position = Duration.zero;

  void emit([ProcessingStateMessage state = ProcessingStateMessage.ready]) => events.add(
    PlaybackEventMessage(
      processingState: state,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: position,
      duration: const Duration(minutes: 4),
      icyMetadata: null,
      currentIndex: index,
      androidAudioSessionId: null,
    ),
  );

  /// What Android reports when the network goes away.
  void fail() => events.add(
    PlaybackEventMessage(
      processingState: ProcessingStateMessage.idle,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: position,
      duration: const Duration(minutes: 4),
      icyMetadata: null,
      currentIndex: index,
      androidAudioSessionId: null,
      errorCode: 0,
      errorMessage: 'network',
    ),
  );

  /// The current song ends and the next one starts by itself.
  void advance() {
    index++;
    position = Duration.zero;
    emit();
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    loads++;
    if (failLoads) throw PlayerException(0, 'offline', null);
    index = request.initialIndex ?? 0;
    position = request.initialPosition ?? Duration.zero;
    emit();
    return LoadResponse(duration: const Duration(minutes: 4));
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    seeks++;
    index = request.index ?? index;
    position = request.position ?? Duration.zero;
    emit();
    return SeekResponse();
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    playing = true;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    playing = false;
    return PauseResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    volume = request.volume;
    if (volume < lowestVolume) lowestVolume = volume;
    return SetVolumeResponse();
  }

  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(ConcatenatingInsertAllRequest request) async {
    added += request.children.length;
    return ConcatenatingInsertAllResponse();
  }

  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest request,
  ) async {
    removed.add((request.startIndex, request.endIndex));
    return ConcatenatingRemoveRangeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest r) async => SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest r) async => SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(SetSkipSilenceRequest r) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest r) async => SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(SetShuffleModeRequest r) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(SetShuffleOrderRequest r) async =>
      SetShuffleOrderResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest r,
  ) async => SetAndroidAudioAttributesResponse();
  @override
  Future<DisposeResponse> dispose(DisposeRequest r) async => DisposeResponse();
}

/// Stands in for Android's USB output.
class FakeUsb implements BitPerfect {
  bool plugged = true;
  bool wanted = false;

  @override
  void Function(AudioOutput)? onChanged;

  AudioOutput get now => AudioOutput(
    kind: plugged ? OutputKind.usb : OutputKind.speaker,
    supported: true,
    offered: plugged,
    active: plugged && wanted,
  );

  void plug(bool v) {
    plugged = v;
    onChanged!(now);
  }

  @override
  Future<AudioOutput> request(bool on) async {
    wanted = on;
    return now;
  }

  @override
  Future<AudioOutput> output() async => now;
}

/// Stands in for Android's connection.
class FakeMonitor implements NetworkMonitor {
  NetworkCost now = const NetworkCost();

  @override
  void Function(NetworkCost)? onChanged;

  void change({bool metered = true, bool roaming = false, bool dataSaver = false}) =>
      onChanged!(now = NetworkCost(metered: metered, roaming: roaming, dataSaver: dataSaver));

  @override
  Future<NetworkCost> status() async => now;

  @override
  Future<void> openDataSettings() async {}
}

/// Remembers what it was asked to prepare.
class FakeServer implements SongSource {
  List<String> prepared = [];

  @override
  void clear() {}

  @override
  Future<void> close() async {}

  @override
  Future<List<Uri>> addresses(List<Uri> urls) async => urls;

  @override
  void prepare(List<Uri> urls, {required int bytes, Iterable<Uri> keep = const []}) =>
      prepared = [for (final u in urls) u.pathSegments.last];
}

/// Six songs per request. Every third one is a station announcement.
String playlistJson(Uri u) {
  final chan = int.parse(u.queryParameters['chan']!);
  final after = u.queryParameters['event'];
  final first = after == null ? 100 + chan * 1000 : int.parse(after) + 1;
  return jsonEncode({
    'songs': [
      for (var e = first; e < first + 6; e++)
        {
          'event_id': e,
          'song_id': '$e',
          'title': 'Song $e',
          'artist': 'A',
          'duration': 240000,
          'type': e % 3 == 0 ? 'P' : 'M',
          'isPlayableAfterSkip': e % 3 != 0,
          'gapless_url': 'https://x/$e.m4a',
        },
    ],
    'resume_position': {'songs_index': 0, 'position_millis': after == null ? 60000 : 0},
  });
}

final channelsJson = jsonEncode([
  for (final c in const [main0, rock, sanctuary])
    {...c.toJson(), 'image': 'https://img.radioparadise.com/channels/0/${c.id}/cover/0.jpg'},
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final name in ['com.ryanheise.audio_session', 'com.ryanheise.android_audio_manager']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    await AudioSession.instance;
  });

  late FakePlatform platform;
  late RadioHandler radio;
  late FakeUsb usb;
  late FakeServer server;
  late FakeMonitor connection;
  late Store store;
  late List<Uri> requests;
  late bool online;

  var clock = DateTime(2026);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = Store(await SharedPreferences.getInstance());
    JustAudioPlatform.instance = platform = FakePlatform();
    requests = [];
    online = true;
    clock = DateTime(2026);
    final client = MockClient((r) async {
      requests.add(r.url);
      if (!online) throw http.ClientException('offline');
      if (r.url.path.endsWith('now_playing')) {
        return http.Response(jsonEncode({'title': 'Live song', 'artist': 'B'}), 200);
      }
      if (r.url.path.endsWith('list_chan')) return http.Response(channelsJson, 200);
      return http.Response(playlistJson(r.url), 200);
    });
    radio = RadioHandler(
      RadioApi(playerId: 't', client: client),
      store,
      player: AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false),
      usb: usb = FakeUsb(),
      server: server = FakeServer(),
      monitor: connection = FakeMonitor(),
      second: const Duration(milliseconds: 10),
      now: () => clock,
    );
  });
  tearDown(() => radio.stop());

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  Future<void> settle() => wait(60);
  String? title() => radio.state.value.song?.title;

  test('joins the live position and plays', () async {
    radio.selectChannel(main0);
    await settle();
    expect(title(), 'Song 100');
    expect(platform.player.position, const Duration(minutes: 1));
    expect(platform.player.playing, isTrue);
    expect(radio.state.value.loading, isFalse);
    expect(radio.playbackState.value.playing, isTrue);
  });

  test('skip never lands on an announcement', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToNext();
    await settle();
    expect(title(), 'Song 101');
    radio.skipToNext();
    await settle();
    expect(title(), 'Song 103');
  });

  test('announcements still play in the normal flow', () async {
    radio.selectChannel(main0);
    await settle();
    platform.player.advance();
    platform.player.advance();
    await settle();
    expect(radio.state.value.song!.isPromo, isTrue);
  });

  test('fetches more songs before the queue runs out', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToIndex(4);
    await settle();
    expect(requests.last.queryParameters['event'], '105');
    expect(platform.player.added, 6);
    expect(radio.state.value.songs, hasLength(12));
  });

  test('previous restarts, or goes back early in a song', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToNext();
    await settle();
    radio.skipToPrevious();
    await settle();
    expect(title(), 'Song 100');
  });

  test('pause and play keep the place', () async {
    radio.selectChannel(main0);
    await settle();
    radio.pause();
    await settle();
    expect(platform.player.playing, isFalse);
    radio.play();
    await settle();
    expect(platform.player.playing, isTrue);
    expect(platform.player.loads, 1);
  });

  test('a long pause rejoins live', () async {
    radio.selectChannel(main0);
    await settle();
    radio.pause();
    clock = clock.add(const Duration(hours: 1));
    radio.play();
    await settle();
    expect(platform.player.loads, 2);
    expect(requests.last.queryParameters['action'], 'sync_chan_0');
  });

  test('switching channel mid-load ends on the last one picked', () async {
    radio.selectChannel(main0);
    radio.selectChannel(rock);
    await settle();
    expect(radio.state.value.channel!.id, '2');
    expect(title(), 'Song 2100');
  });

  test('starting offline retries and then plays', () async {
    online = false;
    radio.selectChannel(main0);
    await wait(10);
    expect(radio.state.value.error, 'Reconnecting…');
    expect(radio.state.value.loading, isTrue);
    online = true;
    await wait(150);
    expect(title(), 'Song 100');
    expect(radio.state.value.error, isNull);
    expect(platform.player.playing, isTrue);
  });

  test('gives up after a while and play tries again', () async {
    online = false;
    radio.selectChannel(main0);
    await wait(1600);
    expect(radio.state.value.error, contains('Lost the connection'));
    expect(radio.state.value.loading, isFalse);
    final before = requests.length;
    await wait(1600);
    expect(requests.length, before);
    online = true;
    radio.play();
    await settle();
    expect(platform.player.playing, isTrue);
  });

  test('a drop mid-song resumes the same song and position', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToNext();
    await settle();
    platform.player.position = const Duration(seconds: 90);
    platform.player.emit();
    await settle();
    platform.player.fail();
    await wait(150);
    expect(title(), 'Song 101');
    expect(platform.player.index, 1);
    expect(platform.player.position.inSeconds, greaterThanOrEqualTo(90));
    expect(platform.player.playing, isTrue);
  });

  test('pause cancels a pending reconnect', () async {
    online = false;
    radio.selectChannel(main0);
    await wait(10);
    radio.pause();
    online = true;
    await wait(300);
    expect(platform.inits, 0);
    expect(radio.state.value.loading, isFalse);
  });

  test('plain streams show song info and cannot skip', () async {
    radio.selectChannel(sanctuary);
    await settle();
    expect(radio.state.value.isStream, isTrue);
    expect(title(), 'Live song');
    radio.skipToNext();
    await settle();
    expect(platform.player.loads, 1);
  });

  test('sleep timer fades, pauses and restores the volume', () async {
    radio.selectChannel(main0);
    await settle();
    radio.setSleep(SleepMode.timed, const Duration(milliseconds: 200));
    await settle();
    expect(platform.player.playing, isTrue);
    await wait(500);
    expect(platform.player.playing, isFalse);
    expect(platform.player.volume, 1);
    expect(radio.state.value.sleep, SleepMode.off);
  });

  test('sleep at end of song', () async {
    radio.selectChannel(main0);
    await settle();
    radio.setSleep(SleepMode.endOfSong);
    platform.player.advance();
    await settle();
    expect(platform.player.playing, isFalse);
  });

  test('changing quality keeps the song and position', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToNext();
    await settle();
    platform.player.position = const Duration(seconds: 30);
    platform.player.emit();
    await settle();
    radio.setQuality(Quality.flac);
    await settle();
    expect(requests.last.queryParameters['bitrate'], '4');
    expect(title(), 'Song 101');
    expect(platform.player.position.inSeconds, greaterThanOrEqualTo(30));
  });

  test('bit-perfect is off until asked for, then keeps the place', () async {
    store.quality = Quality.flac;
    radio.selectChannel(main0);
    await settle();
    expect(usb.wanted, isFalse);
    platform.player.position = const Duration(seconds: 30);
    platform.player.emit();
    await settle();
    await radio.setBitPerfect(true);
    expect(radio.output.value.active, isTrue);
    expect(platform.player.seeks, 1);
    expect(platform.player.loads, 1);
    expect(platform.player.position.inSeconds, greaterThanOrEqualTo(30));
  });

  test('bit-perfect picks lossless, and leaving lossless ends it', () async {
    store.quality = Quality.high;
    radio.selectChannel(main0);
    await settle();
    radio.setBitPerfect(true);
    await settle();
    expect(store.quality, Quality.flac);
    expect(requests.last.queryParameters['bitrate'], '4');
    expect(radio.output.value.active, isTrue);
    radio.setQuality(Quality.high);
    await settle();
    expect(usb.wanted, isFalse);
  });

  test('a DAC plugged in later goes bit-perfect without losing the place', () async {
    usb.plugged = false;
    store.quality = Quality.flac;
    store.bitPerfect = true;
    radio.selectChannel(main0);
    await settle();
    expect(radio.output.value.active, isFalse);
    usb.plug(true);
    await settle();
    expect(radio.output.value.active, isTrue);
    expect(platform.player.seeks, 1);
    expect(title(), 'Song 100');
  });

  test('channels with their own stream are not called bit-perfect', () async {
    store.quality = Quality.flac;
    store.bitPerfect = true;
    radio.selectChannel(sanctuary);
    await settle();
    expect(usb.wanted, isFalse);
  });

  test('stopping gives the DAC back', () async {
    store.quality = Quality.flac;
    store.bitPerfect = true;
    radio.selectChannel(main0);
    await settle();
    expect(usb.wanted, isTrue);
    await radio.stop();
    expect(usb.wanted, isFalse);
  });

  test('sleep timer does not touch the volume in bit-perfect mode', () async {
    store.quality = Quality.flac;
    store.bitPerfect = true;
    radio.selectChannel(main0);
    await settle();
    radio.setSleep(SleepMode.timed, const Duration(milliseconds: 20));
    await settle();
    expect(platform.player.playing, isFalse);
    expect(platform.player.lowestVolume, 1);
  });

  test('a skip shows the next song at once, and quick taps add up', () async {
    radio.selectChannel(main0);
    await settle();
    expect(title(), 'Song 100');
    radio.skipToNext();
    expect(title(), 'Song 101');
    radio.skipToNext();
    // 102 is an announcement.
    expect(title(), 'Song 103');
    await settle();
    expect(title(), 'Song 103');
    expect(platform.player.index, 3);
  });

  test('the next songs are prepared, without announcements', () async {
    radio.selectChannel(main0);
    await settle();
    expect(server.prepared, ['101.m4a', '103.m4a', '104.m4a']);
    radio.skipToNext();
    radio.skipToNext();
    await settle();
    // By now the queue has been extended past the announcement 105.
    expect(server.prepared, ['104.m4a', '106.m4a', '107.m4a']);
  });

  test('repeated player reports do not flood the system', () async {
    radio.selectChannel(main0);
    await settle();
    var updates = 0;
    final sub = radio.playbackState.listen((_) => updates++);
    await settle();
    updates = 0;
    for (var i = 0; i < 100; i++) {
      platform.player.position += const Duration(milliseconds: 15);
      platform.player.emit();
      await wait(5);
    }
    expect(updates, lessThan(5));
    sub.cancel();
  });

  String? bitrate() => requests.last.queryParameters['bitrate'];
  MediaControl? heart() =>
      radio.playbackState.value.controls.where((c) => c.action == MediaAction.custom).firstOrNull;

  test('Auto follows the connection and is never lossless', () {
    Quality auto({bool metered = true, bool roaming = false, bool saver = false}) =>
        qualityFor(null, NetworkCost(metered: metered, roaming: roaming, dataSaver: saver));
    expect(auto(metered: false), Quality.high);
    expect(auto(), Quality.standard);
    expect(auto(roaming: true), Quality.saver);
    expect(auto(saver: true), Quality.saver);
    // Data Saver does not apply to Wi-Fi.
    expect(auto(metered: false, saver: true), Quality.high);
  });

  test('a picked quality stays, except with Data Saver', () {
    expect(qualityFor(Quality.flac, const NetworkCost(metered: true, roaming: true)), Quality.flac);
    expect(qualityFor(Quality.flac, const NetworkCost(metered: true, dataSaver: true)), Quality.saver);
  });

  test('a new install starts on Auto', () async {
    expect(store.quality, isNull);
    radio.selectChannel(main0);
    await settle();
    expect(bitrate(), '3');
  });

  test('updating keeps lossless for who used bit-perfect, and Auto can still be picked', () async {
    SharedPreferences.setMockInitialValues({'bit_perfect': true});
    final prefs = await SharedPreferences.getInstance();
    expect(Store(prefs).quality, Quality.flac);
    Store(prefs).quality = null;
    expect(Store(prefs).quality, isNull);
  });

  test('leaving Wi-Fi changes the next songs without touching this one', () async {
    radio.selectChannel(main0);
    await settle();
    final before = platform.player.added;
    connection.change();
    await settle();
    expect(bitrate(), '2');
    expect(requests.last.queryParameters['event'], '100');
    expect(platform.player.loads, 1);
    expect(platform.player.seeks, 0);
    expect(platform.player.removed.last.$1, 1);
    expect(platform.player.added - before, 6);
    expect([for (final x in radio.state.value.songs) x.eventId], [100, 101, 102, 103, 104, 105, 106]);
    // The same connection again asks for nothing.
    final asked = requests.length;
    connection.change();
    await settle();
    expect(requests, hasLength(asked));
  });

  test('a skip while the connection changes lands on the right song', () async {
    radio.selectChannel(main0);
    await settle();
    connection.change();
    radio.skipToNext();
    await settle();
    expect(title(), 'Song 101');
    expect(platform.player.index, 1);
    expect(bitrate(), '2');
    expect(radio.state.value.songs.last.eventId, 107);
  });

  test('Data Saver lowers the quality at once and keeps the place', () async {
    store.quality = Quality.flac;
    radio.selectChannel(main0);
    await settle();
    platform.player.position = const Duration(seconds: 30);
    platform.player.emit();
    await settle();
    connection.change(dataSaver: true);
    await settle();
    expect(bitrate(), '1');
    expect(platform.player.loads, 2);
    expect(title(), 'Song 100');
    expect(platform.player.position.inSeconds, greaterThanOrEqualTo(30));
    expect(radio.savesData, isTrue);
    expect(store.quality, Quality.flac);
  });

  test('Data Saver during a pause waits for play, then keeps the song', () async {
    radio.selectChannel(main0);
    await settle();
    radio.skipToNext();
    await settle();
    await radio.pause();
    final asked = requests.length;
    connection.change(dataSaver: true);
    await settle();
    expect(requests, hasLength(asked));
    radio.play();
    await settle();
    expect(bitrate(), '1');
    expect(title(), 'Song 101');
    expect(platform.player.playing, isTrue);
  });

  test('roaming plays on unless the listener says no', () async {
    radio.selectChannel(main0);
    await settle();
    connection.change(roaming: true);
    await settle();
    expect(radio.state.value.playing, isTrue);
    expect(bitrate(), '1');
    await radio.setNoRoaming(true);
    await settle();
    expect(radio.state.value.playing, isFalse);
    expect(radio.state.value.error, contains('roaming'));
    // The notification stays, so there is something to press play on.
    expect(radio.playbackState.value.processingState, AudioProcessingState.ready);
  });

  test('no roaming: nothing plays until the phone is back', () async {
    store.noRoaming = true;
    connection.change(roaming: true);
    radio.selectChannel(main0);
    await settle();
    expect(requests, isEmpty);
    radio.play();
    radio.skipToNext();
    await settle();
    expect(requests, isEmpty);
    expect(radio.state.value.playing, isFalse);
    expect(radio.state.value.loading, isFalse);
    connection.change();
    await settle();
    expect(radio.state.value.error, isNull);
    expect(radio.state.value.playing, isFalse);
    radio.play();
    await settle();
    expect(radio.state.value.playing, isTrue);
  });

  test('a reconnect does not get around no roaming', () async {
    store.noRoaming = true;
    radio.selectChannel(main0);
    await settle();
    online = false;
    platform.player.fail();
    connection.change(roaming: true);
    online = true;
    final asked = requests.length;
    await wait(300);
    expect(requests, hasLength(asked));
    expect(radio.state.value.playing, isFalse);
  });

  test('the heart in the notification likes the song and follows the app', () async {
    radio.selectChannel(main0);
    await settle();
    expect(heart()!.androidIcon, 'drawable/ic_like');
    await radio.customAction(heart()!.customAction!.name);
    expect(store.liked.single.songId, '100');
    expect(heart()!.androidIcon, 'drawable/ic_liked');
    radio.skipToNext();
    await settle();
    expect(heart()!.androidIcon, 'drawable/ic_like');
    store.toggleLike(radio.state.value.song!);
    expect(heart()!.androidIcon, 'drawable/ic_liked');
  });

  test('announcements have no heart', () async {
    radio.selectChannel(main0);
    await settle();
    platform.player
      ..advance()
      ..advance();
    await settle();
    expect(radio.state.value.song!.isPromo, isTrue);
    expect(heart(), isNull);
  });

  test('a car gets the channels with pictures it can load', () async {
    final items = await radio.getChildren(AudioService.browsableRootId);
    expect(items.map((i) => i.title), ['Main', 'Rock', 'Sanctuary']);
    expect(items.every((i) => i.playable!), isTrue);
    expect('${items[1].artUri}', 'content://com.leorigna.rpplayer.art/channels/0/2/cover/0.jpg');
    expect(items[1].artist, rock.about);
    expect(await radio.getChildren('2'), isEmpty);
    expect(radio.state.value.playing, isFalse);
  });

  test('a car can pick a channel before the app has loaded anything', () async {
    await radio.playFromMediaId('2');
    await settle();
    expect(radio.state.value.channel!.id, '2');
    expect(platform.player.playing, isTrue);
  });

  test('a car can press play right at the start, and gets the last channel', () async {
    store
      ..cachedChannels = const [main0, rock]
      ..lastChannel = '2';
    unawaited(radio.init());
    await radio.play();
    await settle();
    expect(radio.state.value.channel!.id, '2');
    expect(platform.player.playing, isTrue);
  });

  test('voice picks the channel it names', () async {
    await radio.playFromSearch('rock on radio paradise');
    await settle();
    expect(radio.state.value.channel!.id, '2');
    expect(platform.player.playing, isTrue);
  });

  test('voice without a channel goes on with the last one', () async {
    radio.selectChannel(rock);
    await settle();
    await radio.pause();
    await radio.playFromSearch('');
    await settle();
    expect(radio.state.value.channel!.id, '2');
    expect(platform.player.playing, isTrue);
    final loads = platform.player.loads;
    await radio.playFromSearch('some music');
    await settle();
    expect(platform.player.loads, loads);
  });

  test('a car hears why there is no music', () async {
    online = false;
    await radio.play();
    expect(radio.playbackState.value.errorMessage, contains('Check your connection'));
    online = true;
    await radio.play();
    await settle();
    expect(radio.playbackState.value.errorMessage, isNull);
    expect(platform.player.playing, isTrue);
  });
}
