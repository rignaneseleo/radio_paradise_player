import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_paradise_player/song_server_isolate.dart';

/// A station on its own thread, so it keeps answering while the test blocks this one.
Future<void> _station(SendPort ready) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  ready.send(server.port);
  await for (final r in server) {
    r.response.add(List.filled(3000000, 7));
    await r.response.close();
  }
}

/// Reads a song like the player does, from a third thread. Gives the milliseconds it took.
Future<int> _read(Uri url) => Isolate.run(() async {
  final watch = Stopwatch()..start();
  final response = await (await HttpClient().getUrl(url)).close();
  final size = await response.fold(0, (n, chunk) => n + chunk.length);
  return size == 3000000 ? watch.elapsedMilliseconds : -1;
});

void main() {
  late Isolate station;
  late Uri song;
  late SongServerIsolate songs;

  setUp(() async {
    final ready = ReceivePort();
    station = await Isolate.spawn(_station, ready.sendPort);
    song = Uri.parse('http://127.0.0.1:${await ready.first}/song.flac');
    songs = SongServerIsolate();
  });

  tearDown(() async {
    await songs.close();
    station.kill();
  });

  test('music keeps flowing while the screen is busy', () async {
    final local = (await songs.addresses([song])).single;
    expect(local, isNot(song));
    final time = _read(local);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    sleep(const Duration(seconds: 2));
    expect(await time, inInclusiveRange(0, 1500));
  });

  test('works again after closing', () async {
    await songs.addresses([song]);
    await songs.close();
    final local = (await songs.addresses([song])).single;
    songs
      ..prepare([song], bytes: 1000)
      ..clear();
    expect(local, isNot(song));
    final again = (await songs.addresses([song])).single;
    expect(await _read(again), greaterThanOrEqualTo(0));
  });
}
