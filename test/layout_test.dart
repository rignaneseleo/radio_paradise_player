import 'dart:convert';
import 'dart:ui' as ui;

import 'package:audio_session/audio_session.dart';
import 'package:bit_perfect/bit_perfect.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AxisDirection, Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:network_cost/network_cost.dart';
import 'package:radio_paradise_player/account.dart';
import 'package:radio_paradise_player/api.dart';
import 'package:radio_paradise_player/brand.dart';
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
        songId: '${i + 1}',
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
    http.Client? client,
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
    final api = RadioApi(playerId: 't', client: client);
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
    await tester.pumpWidget(RadioApp(radio: radio, store: store, api: api, account: Account(api, store)));
    await tester.pump(const Duration(seconds: 1));
  }

  Rect art(WidgetTester t) => t.getRect(find.byType(Photo));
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

  for (final MapEntry(key: name, value: size) in screens.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('channel list fits: $name, text x$scale', (tester) async {
        await show(tester, size, textScale: scale);
        await tester.tap(find.text('The Main Mix'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('MAIN MIX'), findsOneWidget);
        expect(find.text('On now'), findsOneWidget);
      });
    }
  }

  testWidgets('the menu links to the privacy policy, also on small screens with large text', (tester) async {
    await show(tester, const Size(320, 568), textScale: 2);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('Privacy policy'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    final opened = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        opened.add(call);
        return true;
      },
    );
    await tester.ensureVisible(find.text('Privacy policy'));
    await tester.pump();
    await tester.tap(find.text('Privacy policy'));
    await tester.pump();
    expect(opened.single.arguments['url'], Brand.privacyUrl);
  });

  testWidgets('the menu picks the quality, explains Data Saver and holds the roaming switch', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('network_cost'), (
      c,
    ) async {
      calls.add(c.method);
      return null;
    });
    await show(tester, const Size(411, 914));
    final scope = tester.widget<Scope>(find.byType(Scope));
    await tester.tap(find.byTooltip('Menu'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    Future<void> tap(String text, {double scroll = 100}) async {
      await tester.scrollUntilVisible(find.text(text), scroll, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await tester.pump();
    }

    expect(find.text('Data Saver is on'), findsNothing);
    await tap('Lossless');
    expect(scope.store.quality, Quality.flac);
    await tap('Auto', scroll: -100);
    expect(scope.store.quality, isNull);
    await tap("Don't play while roaming");
    expect(scope.store.noRoaming, isTrue);
    scope.radio.network.value = const NetworkCost(metered: true, dataSaver: true);
    await tester.pump();
    await tap('Data Saver is on', scroll: -100);
    expect(calls, contains('openDataSettings'));
  });

  testWidgets('sheets stay readable on wide screens', (tester) async {
    await show(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('Menu'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(find.byType(SheetTitle)).width, 600);
  });

  testWidgets('sharing offers the installed music apps', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('song_links'), (
      c,
    ) async {
      calls.add(c);
      return switch (c.method) {
        'musicApps' => [
          {'package': 'app.b', 'activity': 'app.b.Main', 'name': 'Book App', 'icon': _pixel},
          {'package': 'app.a', 'activity': 'app.a.Main', 'name': 'Music App', 'icon': _pixel},
        ],
        _ => true,
      };
    });
    await show(tester, const Size(411, 914));
    Future<void> open() async {
      await tester.tap(find.byTooltip('Share or open in another app'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    double top(String app) => tester.getTopLeft(find.text(app)).dy;
    await open();
    expect(find.text('Share song'), findsOneWidget);
    expect(top('Book App'), lessThan(top('Music App')));
    await tester.tap(find.text('Music App'));
    await tester.pump();
    expect(calls.last.method, 'openIn');
    expect((calls.last.arguments as Map)['artist'], 'Artist 0');
    await tester.pump(const Duration(seconds: 1));
    await open();
    expect(top('Music App'), lessThan(top('Book App')));
  });

  for (final size in const [Size(320, 568), Size(914, 411), Size(1280, 800)]) {
    testWidgets('votes and comments fit $size with large text, and load on', (tester) async {
      final asked = <String>[];
      final client = MockClient((r) async {
        final q = r.url.queryParameters;
        if (q['file'] == 'music::song') {
          return http.Response(
            jsonEncode({
              'avg_rating': 6.4,
              'ratings_num': '1586',
              'ratings_dist': [4, 2, 5, 6, 9, 30, 70, 40, 8, 3],
              'total_comments': 22,
              'lyrics': 'La la la',
            }),
            200,
          );
        }
        if (q['file'] == 'comments::list') {
          final from = int.parse(q['comments_offset']!);
          asked.add('${q['order']} $from');
          return http.Response(
            jsonEncode({
              'total_comments': '22',
              'more_comments': from == 0,
              'more_offset': 20,
              'comments': [
                for (var i = from; i < (from == 0 ? 20 : 22); i++)
                  {
                    'cid': '$i',
                    'username': 'listener_with_a_long_name_$i',
                    'posted_time': '6 years ago',
                    'upvotes': 18,
                    'message': '<b>x wrote:</b><div class="quote">Quote</div>Comment number $i',
                  },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });
      await show(tester, size, textScale: 2, client: client);
      await tester.ensureVisible(find.byTooltip('Votes and comments'));
      await tester.pump();
      await tester.tap(find.byTooltip('Votes and comments'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.bySemanticsLabel('Rated 6.4 out of 10 by 1,586 listeners'), findsOneWidget);
      expect(find.text('Comments 22'), findsOneWidget);
      final list = find
          .byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
          .last;
      await tester.scrollUntilVisible(find.text('Comment number 21'), 400, scrollable: list, maxScrolls: 200);
      expect(asked, ['most_popular 0', 'most_popular 20']);

      final sort = find.byTooltip('Sort comments');
      await tester.scrollUntilVisible(sort, -400, scrollable: list, maxScrolls: 200);
      await tester.ensureVisible(sort);
      await tester.pump();
      await tester.tap(sort);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Newest'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(asked.last, 'newest 0');
      await tester.scrollUntilVisible(find.text('Lyrics'), -400, scrollable: list, maxScrolls: 200);
      await tester.ensureVisible(find.text('Lyrics'));
      await tester.pump();
      await tester.tap(find.text('Lyrics'));
      await tester.pump();
      expect(find.text('La la la'), findsOneWidget);
    });
  }

  for (final size in const [Size(320, 568), Size(914, 411), Size(1280, 800)]) {
    testWidgets('the sign-in form fits $size with a keyboard and large text', (tester) async {
      await show(tester, size, textScale: 2);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final account = find.text('Radio Paradise account');
      await tester.scrollUntilVisible(account, 60, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(account);
      await tester.pump();
      await tester.tap(account);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pump();
      final button = find.text('Sign in');
      await tester.scrollUntilVisible(button, 100, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Fill in your username and password.'), findsOneWidget);
    });
  }
}

/// The smallest PNG there is.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Matcher _contains(Rect inner) => predicate<Rect>(
  (outer) => outer.contains(inner.topLeft) && inner.bottom <= outer.bottom && inner.right <= outer.right,
  'contains $inner',
);
