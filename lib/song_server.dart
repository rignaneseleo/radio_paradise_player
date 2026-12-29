import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Where the player reads songs from.
abstract interface class SongSource {
  /// Local addresses for [urls]. Gives the originals back if the phone refuses a local server.
  Future<List<Uri>> addresses(List<Uri> urls);

  /// Fetches the first [bytes] of [urls], one after the other, most important first.
  /// Starts that are not in [urls] or [keep] are dropped.
  void prepare(List<Uri> urls, {required int bytes, Iterable<Uri> keep = const []});

  /// Forgets songs from an earlier queue.
  void clear();

  Future<void> close();
}

/// Makes skipping instant.
///
/// The player reads songs through this small server on the phone. It keeps the
/// first seconds of the next songs in memory, so a skip starts from there while
/// the rest is requested from the station.
class SongServer implements SongSource {
  SongServer({HttpClient? client}) : _client = client ?? HttpClient() {
    // Reusing a connection saves several round trips per song.
    _client.idleTimeout = const Duration(seconds: 60);
    _client.connectionTimeout = const Duration(seconds: 8);
  }

  final HttpClient _client;

  /// Other apps on the phone can reach the port, but can't guess the address.
  final String _key = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  final _songs = <String, Uri>{};
  final _ids = <Uri, String>{};
  int _nextId = 0;
  final _starts = <Uri, _Start>{};
  HttpServer? _server;
  List<Uri> _wanted = const [];
  bool _fetching = false;
  int _startBytes = 0;

  @override
  Future<List<Uri>> addresses(List<Uri> urls) async {
    try {
      final server = _server ??= await _listen();
      return [
        for (final url in urls)
          Uri(
            scheme: 'http',
            host: server.address.address,
            port: server.port,
            pathSegments: [_key, _idOf(url)],
          ),
      ];
    } on SocketException {
      return urls;
    }
  }

  @override
  void clear() {
    _songs.clear();
    _ids.clear();
    _starts.clear();
    _wanted = const [];
  }

  @override
  void prepare(List<Uri> urls, {required int bytes, Iterable<Uri> keep = const []}) {
    _wanted = urls;
    _startBytes = bytes;
    final useful = {...urls, ...keep};
    _starts.removeWhere((url, _) => !useful.contains(url));
    unawaited(_fetchStarts());
  }

  bool isReady(Uri url) => _starts.containsKey(url);

  @override
  Future<void> close() async {
    clear();
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<HttpServer> _listen() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => unawaited(_serve(request)), onError: (_) {});
    return server;
  }

  String _idOf(Uri url) {
    final id = _ids[url] ??= '${_nextId++}';
    _songs[id] = url;
    return id;
  }

  Future<void> _fetchStarts() async {
    if (_fetching) return;
    _fetching = true;
    try {
      while (true) {
        final next = _wanted.where((url) => !_starts.containsKey(url)).firstOrNull;
        if (next == null) return;
        final start = await _fetchStart(next, _startBytes);
        // The queue may have moved on in the meantime.
        if (_wanted.contains(next)) _starts[next] = start;
      }
    } catch (_) {
      // Only an optimisation. Tried again on the next song.
    } finally {
      _fetching = false;
    }
  }

  Future<_Start> _fetchStart(Uri url, int bytes) async {
    final response = await _get(url, 0, bytes - 1);
    final total = _totalOf(response);
    if (total == null) {
      unawaited(response.drain<void>().catchError((_) {}));
      throw HttpException('No range support', uri: url);
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      data.add(chunk);
    }
    return _Start(data.takeBytes(), total, response.headers.contentType);
  }

  Future<HttpClientResponse> _get(Uri url, int from, [int? to]) async {
    final request = await _client.getUrl(url);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-${to ?? ''}');
    // Compressed answers would shift the byte positions.
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    return request.close();
  }

  static int? _totalOf(HttpClientResponse r) {
    final range = r.headers.value(HttpHeaders.contentRangeHeader);
    return r.statusCode != HttpStatus.partialContent || range == null
        ? null
        : int.tryParse(range.split('/').last);
  }

  Future<void> _serve(HttpRequest request) async {
    final out = request.response;
    final path = request.uri.pathSegments;
    final url = path.length == 2 && path.first == _key ? _songs[path.last] : null;
    if (url == null || request.method != 'GET') {
      out.statusCode = HttpStatus.notFound;
      return out.close();
    }

    final range = RegExp(r'^bytes=(\d+)-(\d*)$')
        .firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
    final from = int.parse(range?[1] ?? '0');
    final to = int.tryParse(range?[2] ?? '');

    try {
      final start = _starts[url];
      if (start != null && from < start.data.length && to == null) {
        await _serveFromStart(out, url, start, from, ranged: range != null);
      } else {
        await _pass(out, await _get(url, from, to), ranged: range != null);
      }
      await out.close();
    } catch (_) {
      // Closing early makes the player see a failure, not a short song.
      try {
        if (out.contentLength < 0) out.statusCode = HttpStatus.badGateway;
        await out.close();
      } catch (_) {
        // Expected here. Also when the player has gone, which is normal after a skip.
      }
    }
  }

  Future<void> _serveFromStart(
    HttpResponse out,
    Uri url,
    _Start start,
    int from, {
    required bool ranged,
  }) async {
    out.bufferOutput = false;
    if (start.type != null) out.headers.contentType = start.type;
    out.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    out.contentLength = start.total - from;
    if (ranged) {
      out.statusCode = HttpStatus.partialContent;
      out.headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-${start.total - 1}/${start.total}');
    }
    final have = start.data.length;
    // Ask for the rest right away: it arrives while the start is playing.
    final rest = have < start.total ? _get(url, have) : null;
    // An error is handled where it is awaited, below.
    rest?.ignore();
    out.add(Uint8List.sublistView(start.data, from));
    if (rest == null) return;
    final response = await rest;
    if (_totalOf(response) != start.total) throw HttpException('The song changed', uri: url);
    // Unlike add, this waits when the player has buffered enough.
    await out.addStream(response);
  }

  Future<void> _pass(HttpResponse out, HttpClientResponse response, {required bool ranged}) async {
    out.statusCode = !ranged && response.statusCode == HttpStatus.partialContent
        ? HttpStatus.ok
        : response.statusCode;
    out.contentLength = response.contentLength;
    for (final name in [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.acceptRangesHeader,
      if (ranged) HttpHeaders.contentRangeHeader,
    ]) {
      final value = response.headers.value(name);
      if (value != null) out.headers.set(name, value);
    }
    await out.addStream(response);
  }
}

/// The first part of a song.
class _Start {
  const _Start(this.data, this.total, this.type);

  final Uint8List data;

  /// Size of the whole file.
  final int total;
  final ContentType? type;
}
