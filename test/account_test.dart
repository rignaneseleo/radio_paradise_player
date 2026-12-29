import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:radio_paradise_player/account.dart';
import 'package:radio_paradise_player/api.dart';
import 'package:radio_paradise_player/models.dart';
import 'package:radio_paradise_player/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Behaves like the station's account pages, for the listener ann / secret.
class FakeStation {
  final ratings = <String, int>{};
  final sent = <String>[];
  final requests = <http.Request>[];
  bool offline = false;
  bool forgetsSession = false;

  late final client = MockClient((r) async {
    requests.add(r);
    if (offline) throw http.ClientException('offline');
    final signedIn = !forgetsSession && (r.headers['Cookie'] ?? '').contains('C_passwd=token');
    final q = r.url.queryParameters;
    if (r.url.path == '/api/auth') {
      final ok = signedIn || (r.bodyFields['username'] == 'ann' && r.bodyFields['passwd'] == 'secret');
      if (!ok) return http.Response('{"status": "fail"}', 200);
      return http.Response(
        '{"status": "success", "user_id": "7"}',
        200,
        headers: {
          'set-cookie':
              'C_user_id=7; expires=Wed, 29-Dec-2027 04:31:34 GMT; path=/,'
              'C_username=ann; path=/,C_passwd=token; path=/; secure,C_validated=yes; path=/',
        },
      );
    }
    if (!signedIn) return http.Response('auth failure', 200);
    if (r.url.path == '/api/rating') {
      sent.add('${q['song_id']}=${q['rating']}');
      ratings[q['song_id']!] = int.parse(q['rating']!);
      return http.Response('{"status": "success"}', 200);
    }
    final found = ratings.entries.where((e) => e.value >= int.parse(q['lower_limit']!)).toList();
    final page = found.skip(int.parse(q['list_offset']!)).take(int.parse(q['list_limit']!));
    return http.Response(
      jsonEncode({
        'num_songs': found.length,
        'songs': [
          for (final e in page) {'song_id': e.key, 'title': 'Song ${e.key}', 'artist': 'A'},
        ],
      }),
      200,
    );
  });
}

Song song(String id, {int userRating = 0}) =>
    Song(eventId: 0, songId: id, title: 'Song $id', artist: 'A', userRating: userRating);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeStation station;
  late Store store;
  late RadioApi api;
  late Account account;

  Future<void> settle() => pumpEventQueue(times: 200);

  Future<void> start() async {
    store = Store(await SharedPreferences.getInstance());
    api = RadioApi(playerId: 't', client: station.client);
    account = Account(api, store);
    await account.init();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    station = FakeStation();
    await start();
  });

  test('a wrong password signs nobody in', () async {
    expect(await account.signIn('ann', 'nope'), isFalse);
    expect(account.signedIn, isFalse);
  });

  test('the password is sent in the body and never stored', () async {
    expect(await account.signIn('ann', 'secret'), isTrue);
    await settle();
    expect(account.username, 'ann');
    expect(station.requests.first.method, 'POST');
    expect(station.requests.any((r) => r.url.toString().contains('secret')), isFalse);
    expect('${await const FlutterSecureStorage().readAll()}', isNot(contains('secret')));
  });

  test('the sign-in survives a restart, and signing out ends it', () async {
    await account.signIn('ann', 'secret');
    await settle();
    await start();
    expect(account.signedIn, isTrue);
    await account.signOut();
    await start();
    expect(account.signedIn, isFalse);
  });

  test('the first sign-in joins the likes on both sides', () async {
    station.ratings.addAll({'1': 9, '2': 4, '3': 7});
    account
      ..toggleLike(song('1'))
      ..toggleLike(song('5'));
    await account.signIn('ann', 'secret');
    await settle();
    expect(store.liked.map((s) => s.songId), unorderedEquals(['1', '3', '5']));
    expect(station.ratings, {'1': 9, '2': 4, '3': 7, '5': 8});
  });

  test('all pages are read', () async {
    station.ratings.addAll({for (var i = 1; i <= 120; i++) '$i': 8});
    await account.signIn('ann', 'secret');
    await settle();
    expect(store.liked, hasLength(120));
  });

  test('a like is a rating, and taking it back restores the earlier one', () async {
    await account.signIn('ann', 'secret');
    await settle();
    account.toggleLike(song('1', userRating: 5));
    await settle();
    expect(station.ratings['1'], 8);
    account.toggleLike(song('1', userRating: 8));
    await settle();
    expect(station.ratings['1'], 5);
  });

  test('a higher rating from before is never lowered', () async {
    await account.signIn('ann', 'secret');
    await settle();
    account.toggleLike(song('1', userRating: 10));
    await settle();
    expect(station.ratings['1'], 10);
    account.toggleLike(song('1', userRating: 10));
    account.toggleLike(song('1'));
    await settle();
    expect(station.ratings['1'], 10);
  });

  test('likes wait while offline, in their last state', () async {
    await account.signIn('ann', 'secret');
    await settle();
    station.offline = true;
    account
      ..toggleLike(song('1'))
      ..toggleLike(song('2'))
      ..toggleLike(song('2'));
    await settle();
    expect(store.isLiked(song('1')), isTrue);
    station
      ..offline = false
      ..sent.clear();
    await start();
    await settle();
    expect(station.ratings, {'1': 8, '2': 0});
    expect(store.unsentRatings, isEmpty);
  });

  test('an unliked song does not come back from the account', () async {
    station.ratings['1'] = 9;
    await account.signIn('ann', 'secret');
    await settle();
    account.toggleLike(song('1'));
    await settle();
    // As if the station had kept the rating.
    station.ratings['1'] = 9;
    await start();
    expect(store.liked, isEmpty);
  });

  test('when the station ends the session, likes stay and wait', () async {
    await account.signIn('ann', 'secret');
    await settle();
    station.forgetsSession = true;
    account.toggleLike(song('1'));
    await settle();
    expect(account.expired, isTrue);
    expect(store.unsentRatings, {'1': 8});
    station.forgetsSession = false;
    await account.signIn('ann', 'secret');
    await settle();
    expect(account.expired, isFalse);
    expect(station.ratings['1'], 8);
  });

  test("someone else's likes are not sent to a new account", () async {
    store.likesOwner = '99';
    store.toggleLike(song('1'));
    await account.signIn('ann', 'secret');
    await settle();
    expect(station.sent, isEmpty);
    expect(store.liked, hasLength(1));
  });

  test('without an account nothing is sent', () async {
    account.toggleLike(song('1'));
    await settle();
    expect(store.liked, hasLength(1));
    expect(station.requests, isEmpty);
  });
}
