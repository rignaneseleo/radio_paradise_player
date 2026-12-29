import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_paradise_player/song_server.dart';

/// Real sockets: a small "station" on one side, a plain HTTP client as the player on the other.
void main() {
  final song = List.generate(3000000, (i) => (i * 7 + i ~/ 256) % 256);
  late HttpServer station;
  late SongServer server;
  late HttpClient player;
  late List<String> requests;
  late int sent;
  Duration delay = Duration.zero;
  int? breakAt;
  bool down = false;

  setUp(() async {
    requests = [];
    sent = 0;
    delay = Duration.zero;
    breakAt = null;
    down = false;
    station = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    station.listen((r) async {
      requests.add(r.headers.value('range') ?? 'all');
      await Future<void>.delayed(delay);
      if (down) {
        (await r.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(r.headers.value('range') ?? 'bytes=0-')!;
      final from = int.parse(m[1]!);
      final to = (int.tryParse(m[2]!) ?? song.length - 1).clamp(0, song.length - 1);
      r.response
        ..statusCode = 206
        ..headers.set('content-type', 'audio/flac')
        ..headers.set('content-range', 'bytes $from-$to/${song.length}')
        ..contentLength = to - from + 1;
      Stream<List<int>> body() async* {
        for (var i = from; i <= to; i += 50000) {
          if (breakAt != null && i > breakAt!) throw const SocketException('gone');
          final end = (i + 50000).clamp(0, to + 1);
          sent += end - i;
          yield song.sublist(i, end);
        }
      }

      try {
        await r.response.addStream(body());
        await r.response.close();
      } catch (_) {}
    });
    server = SongServer(client: HttpClient());
    player = HttpClient();
  });
  tearDown(() async {
    player.close(force: true);
    await server.close();
    await station.close(force: true);
  });

  Uri url(int n) => Uri.parse('http://127.0.0.1:${station.port}/$n.flac');
  Future<HttpClientResponse> get(Uri u, [String? range]) async {
    final r = await player.getUrl(u);
    if (range != null) r.headers.set('range', range);
    return r.close();
  }

  Future<List<int>> read(HttpClientResponse r) async => [await for (final c in r) ...c];
  Future<void> ready(int n) async {
    for (var i = 0; i < 200 && !server.isReady(url(n)); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(server.isReady(url(n)), isTrue);
  }

  test('passes a song on, whole or from the middle', () async {
    final local = (await server.addresses([url(1)])).single;
    final whole = await get(local);
    expect(whole.statusCode, 200);
    expect(whole.contentLength, song.length);
    expect(await read(whole), song);
    final part = await get(local, 'bytes=2000000-');
    expect(part.statusCode, 206);
    expect(part.headers.value('content-range'), 'bytes 2000000-2999999/3000000');
    expect(await read(part), song.sublist(2000000));
  });

  test('a prepared song starts without waiting for the station, and is complete', () async {
    final local = (await server.addresses([url(1)])).single;
    server.prepare([url(1)], bytes: 400000);
    await ready(1);
    delay = const Duration(milliseconds: 600);
    final clock = Stopwatch()..start();
    final r = await get(local);
    final chunks = StreamIterator(r);
    await chunks.moveNext();
    expect(clock.elapsedMilliseconds, lessThan(200));
    final all = [...chunks.current];
    while (await chunks.moveNext()) {
      all.addAll(chunks.current);
    }
    expect(r.contentLength, song.length);
    expect(all, song);
    expect(requests, ['bytes=0-399999', 'bytes=400000-']);
  });

  test('a seek inside the prepared part, and one outside it', () async {
    final local = (await server.addresses([url(1)])).single;
    server.prepare([url(1)], bytes: 400000);
    await ready(1);
    expect(await read(await get(local, 'bytes=1000-')), song.sublist(1000));
    expect(await read(await get(local, 'bytes=500000-')), song.sublist(500000));
  });

  test('a song shorter than the prepared part', () async {
    final local = (await server.addresses([url(1)])).single;
    server.prepare([url(1)], bytes: 5000000);
    await ready(1);
    expect(await read(await get(local)), song);
    expect(requests, hasLength(1));
  });

  test('a break in the middle reaches the player as a failure', () async {
    final local = (await server.addresses([url(1)])).single;
    server.prepare([url(1)], bytes: 400000);
    await ready(1);
    breakAt = 1000000;
    await expectLater(get(local).then(read), throwsA(isA<HttpException>()));
  });

  test('a dead station reaches the player as a failure', () async {
    final local = (await server.addresses([url(1)])).single;
    down = true;
    expect((await get(local)).statusCode, 502);
  });

  test('a player that stops reading or leaves does not pull the whole song', () async {
    final local = (await server.addresses([url(1)])).single;
    // Fill the network buffers of the system, but not the whole song.
    final socket = await Socket.connect(local.host, local.port);
    socket.write('GET ${local.path} HTTP/1.1\r\nHost: x\r\n\r\n');
    final sub = socket.listen((_) {});
    sub.pause();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    socket.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final then = sent;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(sent, then);
  });

  test('keeps only the songs that are still useful', () async {
    server.prepare([url(1), url(2)], bytes: 1000);
    await ready(2);
    server.prepare([url(3)], keep: [url(2)], bytes: 1000);
    await ready(3);
    expect(server.isReady(url(1)), isFalse);
    expect(server.isReady(url(2)), isTrue);
  });

  test('other apps cannot use it without the address', () async {
    final local = (await server.addresses([url(1)])).single;
    expect((await get(local.replace(path: '/0'))).statusCode, 404);
    expect((await get(local.replace(path: '/wrong/0'))).statusCode, 404);
  });
}
