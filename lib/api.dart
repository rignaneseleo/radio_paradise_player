import 'dart:convert';

import 'package:http/http.dart' as http;

import 'comments.dart';
import 'models.dart';

/// The station no longer accepts the sign-in.
class SignedOut implements Exception {
  const SignedOut();
}

/// Client for the endpoints the official player uses.
class RadioApi {
  RadioApi({required this.playerId, http.Client? client}) : _client = client ?? http.Client();

  static const _host = 'api.radioparadise.com';

  /// Random per install. The server keys the listening position on it.
  final String playerId;
  final http.Client _client;

  /// The signed-in listener's cookies. Empty means anonymous.
  Map<String, String> session = const {};

  /// The cookies the station gives anyone who visits. Comments need them.
  Map<String, String> _visitor = const {};

  static String _cookie(Map<String, String> c) =>
      [for (final e in c.entries) '${e.key}=${e.value}'].join('; ');

  Future<dynamic> _get(String path, Map<String, String> query, {Map<String, String>? cookies}) async =>
      _decode(
        await _client
            .get(
              Uri.https(_host, path, query),
              headers: {
                'Accept': 'application/json',
                if ((cookies ?? session).isNotEmpty) 'Cookie': _cookie(cookies ?? session),
              },
            )
            .timeout(const Duration(seconds: 15)),
      );

  dynamic _decode(http.Response res) {
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}');
    final body = utf8.decode(res.bodyBytes);
    // Plain text with status 200.
    if (const {'auth failure', 'cookie auth failure'}.contains(body.trim())) throw const SignedOut();
    return jsonDecode(body);
  }

  /// Returns the session cookies, or null when the name or password is wrong.
  /// The password goes in the body, so it does not end up in address logs.
  Future<Map<String, String>?> signIn(String username, String password) async {
    final res = await _client
        .post(
          Uri.https(_host, '/api/auth'),
          headers: const {'Accept': 'application/json'},
          body: {'username': username, 'passwd': password},
        )
        .timeout(const Duration(seconds: 15));
    final user = _decode(res);
    if (user is! Map || user['status'] == 'fail') return null;
    final cookies = _sessionCookies(res);
    return _complete(cookies) ? cookies : null;
  }

  /// Extends the session. Returns the new cookies, or null when there are none.
  Future<Map<String, String>?> refreshSession() async {
    final res = await _client
        .get(
          Uri.https(_host, '/api/auth'),
          headers: {'Accept': 'application/json', 'Cookie': _cookie(session)},
        )
        .timeout(const Duration(seconds: 15));
    _decode(res);
    final cookies = {...session, ..._sessionCookies(res)};
    return _complete(cookies) && cookies['C_user_id'] == session['C_user_id'] ? cookies : null;
  }

  static bool _complete(Map<String, String> c) =>
      (c['C_user_id'] ?? '').isNotEmpty && (c['C_passwd'] ?? '').isNotEmpty;

  static Map<String, String> _sessionCookies(http.Response res) => {
    for (final m in RegExp(r'(?:^|[,\s])(C_\w+)=([^;,\s]*)').allMatches(res.headers['set-cookie'] ?? ''))
      if (m[2]!.isNotEmpty && m[2] != 'deleted') m[1]!: m[2]!,
  };

  /// Rates a song from 1 to 10. 0 stands for no rating. False when the station refuses it.
  Future<bool> rate(String songId, int rating) async {
    final data = await _get('/api/rating', {'song_id': songId, 'rating': '$rating'});
    return data is Map && data['status'] == 'success';
  }

  /// The songs the signed-in listener rated [from] or higher, a page at a time.
  Future<List<Song>> ratedSongs({required int from, required int offset, required int limit}) async {
    final data = await _get('/siteapi.php', {
      'file': 'account::profile-favorites',
      'profile_user_id': session['C_user_id'] ?? '',
      'mode': 'High',
      'lower_limit': '$from',
      'upper_limit': '10',
      'list_limit': '$limit',
      'list_offset': '$offset',
    });
    return [
      for (final s in ((data as Map)['songs'] as List? ?? const []))
        Song.fromJson((s as Map).cast<String, dynamic>()),
    ].where((s) => s.hasDetails).toList();
  }

  Future<List<Channel>> channels() async {
    final data = await _get('/api/list_chan', {'ver': '3'}) as List;
    return [for (final c in data) Channel.fromJson((c as Map).cast<String, dynamic>())];
  }

  /// Upcoming songs. With [afterEvent] it continues from that point, without it
  /// starts at the live position.
  Future<Playlist> playlist(Channel channel, Quality quality, {int? afterEvent}) async {
    final data = await _get('/api/gapless', {
      'chan': channel.id,
      'bitrate': '${quality.code}',
      'lengthMinutes': '60',
      'player_id': playerId,
      if (afterEvent != null) 'event': '$afterEvent' else 'action': 'sync_chan_${channel.id}',
    });
    return Playlist.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<Song?> nowPlaying(Channel channel) async {
    final data = await _get('/api/now_playing', {'chan': channel.id});
    final song = Song.fromJson((data as Map).cast<String, dynamic>());
    return song.title.isEmpty ? null : song;
  }

  Future<SongDetails> details(String songId) async {
    final data = await _get('/siteapi.php', {'file': 'music::song', 'withWiki': 'true', 'song_id': songId});
    return SongDetails.fromJson((data as Map).cast<String, dynamic>());
  }

  /// Listener comments on a song, a page at a time. Reading them needs no account, so the
  /// listener's own session is never sent along.
  Future<CommentPage> comments(
    String songId, {
    CommentOrder order = CommentOrder.popular,
    int offset = 0,
  }) async {
    Future<dynamic> load() => _get('/siteapi.php', {
      'file': 'comments::list',
      'song_id': songId,
      'comments_num': '20',
      'order': order.code,
      'comments_offset': '$offset',
    }, cookies: _visitor);

    if (_visitor.isEmpty) await _visit();
    dynamic data;
    try {
      data = await load();
    } on SignedOut {
      await _visit();
      data = await load();
    }
    return CommentPage.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> _visit() async {
    final res = await _client
        .get(Uri.https(_host, '/api/auth'), headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    _decode(res);
    _visitor = _sessionCookies(res);
  }
}
