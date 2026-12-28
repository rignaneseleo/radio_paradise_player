import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

/// Client for the endpoints the official player uses. Anonymous only.
class RadioApi {
  RadioApi({required this.playerId, http.Client? client}) : _client = client ?? http.Client();

  static const _host = 'api.radioparadise.com';

  /// Random per install. The server keys the listening position on it.
  final String playerId;
  final http.Client _client;

  Future<dynamic> _get(String path, Map<String, String> query) async {
    final res = await _client
        .get(Uri.https(_host, path, query), headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', res.request?.url);
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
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
}
