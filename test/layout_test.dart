import 'dart:ui' as ui;

import 'package:audio_session/audio_session.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:radio_paradise_player/api.dart';
import 'package:radio_paradise_player/main.dart';
import 'package:radio_paradise_player/models.dart';
import 'package:radio_paradise_player/player.dart';
import 'package:radio_paradise_player/store.dart';
import 'package:radio_paradise_player/ui/artwork.dart';
import 'package:radio_paradise_player/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Draws the player on many screens. Any overflow fails the test by itself.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final name in ['com.ryanheise.audio_session', 'com.ryanheise.android_audio_manager']) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      MethodChannel(name),
      (_) async => null,
    );
  }

  const longTitle = 'A Rather Long Song Title That Needs More Than One Line, Pt. 2 (Live)';
  final songs = [
    for (var i = 0; i < 12; i++)
      Song(
        eventId: i,
        songId: '$i',
        title: i == 0 ? longTitle : 'Song $i',
        artist: 'Artist $i',
        album: 'Album',
        cover: '',
        duration: const Duration(minutes: 4),
      ),
  ];

  Future<void> show(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
    ui.Rect? fold,
    ui.DisplayFeatureState posture = ui.DisplayFeatureState.postureHalfOpened,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    if (fold != null) {
      tester.view.displayFeatures = [
        ui.DisplayFeature(bounds: fold, type: ui.DisplayFeatureType.fold, state: posture),
      ];
    }
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    SharedPreferences.setMockInitialValues({});
    final store = Store(await SharedPreferences.getInstance());
    final api = RadioApi(playerId: 't');
    await AudioSession.instance;
    final radio = RadioHandler(
      api,
      store,
      player: AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false),
      usb: BitPerfect(),
    );
    radio.state.value = RadioState(
      channels: const [Channel(id: '0', title: 'The Main Mix', streamName: 'main-mix')],
      channel: const Channel(id: '0', title: 'The Main Mix', streamName: 'main-mix'),
      songs: songs,
    );
    await tester.pumpWidget(RadioApp(radio: radio, store: store, api: api));
    await tester.pump(const Duration(seconds: 1));
  }

  Rect art(WidgetTester t) => t.getRect(find.byType(Backdrop));
  Rect play(WidgetTester t) => t.getRect(find.bySemanticsLabel('Play'));

  const screens = {
    'small phone': Size(320, 568),
    'phone': Size(411, 914),
    'phone on its side': Size(914, 411),
    'small phone on its side': Size(568, 320),
    'folded cover screen': Size(344, 882),
    'unfolded': Size(674, 841),
    'unfolded, wide': Size(841, 674),
    'unfolded, almost square': Size(832, 750),
    'small tablet': Size(600, 960),
    'small tablet on its side': Size(960, 600),
    'tablet': Size(800, 1280),
    'tablet on its side': Size(1280, 800),
    'large tablet on its side': Size(1480, 924),
    'split screen': Size(500, 420),
  };
  for (final MapEntry(key: name, value: size) in screens.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$name fits, text x$scale', (tester) async {
        await show(tester, size, textScale: scale);
        expect(find.text(longTitle), findsOneWidget);
        expect(tester.getRect(find.byTooltip('Menu')).top, lessThan(24));
        if (scale == 1 && size.height > 411) {
          expect(Offset.zero & size, _contains(play(tester)));
        }
      });
    }
  }

  testWidgets('unfolded screens put the controls beside the picture', (tester) async {
    await show(tester, const Size(674, 841));
    expect(play(tester).left, greaterThan(art(tester).right));
  });

  testWidgets('tablets keep the queue in view, phones do not', (tester) async {
    await show(tester, const Size(1280, 800));
    expect(find.text('Up next'), findsOneWidget);
    expect(find.text('Song 2'), findsOneWidget);
    await show(tester, const Size(411, 914));
    expect(find.text('Up next'), findsNothing);
  });

  testWidgets('half open like a book: nothing crosses the fold', (tester) async {
    await show(tester, const Size(841, 701), fold: const Rect.fromLTWH(420, 0, 0, 701));
    expect(art(tester).right, lessThanOrEqualTo(420));
    expect(play(tester).left, greaterThan(420));
  });

  testWidgets('half open like a laptop: picture above, controls below', (tester) async {
    await show(tester, const Size(411, 914), fold: const Rect.fromLTWH(0, 457, 411, 0));
    expect(art(tester).bottom, lessThanOrEqualTo(457));
    expect(play(tester).top, greaterThan(457));
    expect(tester.getRect(find.byTooltip('Menu')).top, lessThan(24));
  });

  testWidgets('a flat fold without a gap is ignored', (tester) async {
    await show(
      tester,
      const Size(411, 914),
      fold: const Rect.fromLTWH(0, 457, 411, 0),
      posture: ui.DisplayFeatureState.postureFlat,
    );
    expect(art(tester).bottom, greaterThan(457));
  });

  testWidgets('sheets stay readable on wide screens', (tester) async {
    await show(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('Menu'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(find.byType(SheetTitle)).width, 600);
  });
}

Matcher _contains(Rect inner) => predicate<Rect>(
  (outer) => outer.contains(inner.topLeft) && inner.bottom <= outer.bottom && inner.right <= outer.right,
  'contains $inner',
);
