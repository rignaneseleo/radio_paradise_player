const _img = 'https://img.radioparadise.com/';

int _int(Object? v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;

double _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

String _str(Object? v) => v == null ? '' : '$v'.trim();

String _absolute(String base, String path) {
  if (path.isEmpty) return '';
  final url = path.startsWith('http') || path.startsWith('//') ? path : '$base$path';
  return url.startsWith('//') ? 'https:$url' : url;
}

class Channel {
  const Channel({
    required this.id,
    required this.title,
    required this.streamName,
    this.image = '',
    this.banner = '',
    this.listeners = 0,
    this.streamUrl = '',
  });

  final String id;
  final String title;
  final String streamName;
  final String image;

  /// A wide version of [image].
  final String banner;
  final int listeners;

  /// Set only for channels that are a plain live stream.
  final String streamUrl;

  factory Channel.fromJson(Map<String, dynamic> j) => Channel(
    id: _str(j['chan']),
    title: _str(j['title']),
    streamName: _str(j['stream_name']),
    image: _absolute(_img, _str(j['image'])),
    banner: _absolute(_img, _str(j['banner_url'])),
    listeners: _int(j['current_listeners']),
    streamUrl: _str((j['stream'] as Map?)?['stream_url']),
  );

  Map<String, dynamic> toJson() => {
    'chan': id,
    'title': title,
    'stream_name': streamName,
    'image': image,
    'banner_url': banner,
    'current_listeners': listeners,
    'stream': {'stream_url': streamUrl},
  };

  /// What it plays, in a few words. The station does not send this, so a channel it adds later has none.
  String get about => switch (id) {
    '0' => 'Rock, electronica, world and more',
    '1' => 'Quieter songs, gentler pace',
    '2' => 'Rock, from the classics to now',
    '3' => 'Music from all over the world',
    '5' => 'Jazz, grooves and experiments',
    '9' => 'Late-night electronic and R&B',
    '13' => 'Soul, funk and smooth grooves',
    '42' => 'Ambient space music',
    '945' => 'Country, bluegrass and roots',
    '2050' => 'Episodes, streamed live',
    _ => '',
  };

  /// [image] through the app's ChannelArtProvider, because Android Auto does not load web addresses.
  Uri? get carImage {
    final uri = Uri.tryParse(image);
    if (uri == null || uri.host != Uri.parse(_img).host) return null;
    return Uri(scheme: 'content', host: 'com.leorigna.rpplayer.art', path: uri.path);
  }

  /// The live stream for this channel, used when it has no skippable playlist.
  String liveUrl(Quality q) {
    if (streamUrl.isNotEmpty) return streamUrl;
    const base = 'https://stream.radioparadise.com/';
    final main = id == '0';
    return switch (q) {
      Quality.flac => main ? '${base}flac' : '$base$streamName-flac',
      Quality.high => main ? '${base}aac-320' : '$base$streamName-320',
      _ => main ? '${base}aac-128' : '$base$streamName-128',
    };
  }
}

/// The channel a voice request names, or null. Speech recognition may write "rock it" or "para soul".
Channel? channelNamed(String query, List<Channel> channels) {
  const filler = {'the', 'mix', 'radio', 'paradise', 'channel', 'play', 'on'};
  List<String> words(String s) => [
    for (final w in s.toLowerCase().split(RegExp('[^a-z0-9]+')))
      if (w.isNotEmpty && !filler.contains(w)) w,
  ];
  final asked = words(query);
  final names = {for (final c in channels) c: words(c.title).join()}..removeWhere((_, name) => name.isEmpty);
  for (final MapEntry(key: c, value: name) in names.entries) {
    if (asked.join().contains(name)) return c;
  }
  // "Rock" for RockIt!
  for (final MapEntry(key: c, value: name) in names.entries) {
    if (asked.any((w) => w.length > 3 && name.startsWith(w))) return c;
  }
  return null;
}

enum Quality {
  flac(4, 'Lossless', 'FLAC, 44.1 kHz, 16-bit', 360),
  high(3, 'High', '320k AAC', 144),
  standard(2, 'Standard', '128k AAC', 58),
  saver(1, 'Low', '64k AAC', 29);

  const Quality(this.code, this.label, this.format, this.mbPerHour);

  /// Value of the API's `bitrate` parameter.
  final int code;
  final String label;
  final String format;
  final int mbPerHour;

  /// Enough of a song to play about 4 seconds, plus the file header.
  int get startBytes => mbPerHour * 1000000 ~/ 3600 * 4 + 64 * 1024;

  /// Null for an unknown code.
  static Quality? fromCode(int? code) => values.where((q) => q.code == code).firstOrNull;
}

class Song {
  const Song({
    required this.eventId,
    required this.songId,
    required this.title,
    required this.artist,
    this.album = '',
    this.year = '',
    this.duration = Duration.zero,
    this.rating = 0,
    this.userRating = 0,
    this.cover = '',
    this.url = '',
    this.slides = const [],
    this.isPromo = false,
    this.canSkipTo = true,
  });

  final int eventId;
  final String songId;
  final String title;
  final String artist;
  final String album;
  final String year;
  final Duration duration;
  final double rating;

  /// The signed-in listener's own rating, 0 for none.
  final int userRating;
  final String cover;
  final String url;
  final List<String> slides;

  /// Short station announcements between songs.
  final bool isPromo;

  /// False for items the station does not want a skip to land on.
  final bool canSkipTo;

  bool get hasDetails => !isPromo && songId.isNotEmpty && songId != '0';

  String get albumLine => [album, year].where((s) => s.isNotEmpty && s != '0').join(' · ');

  factory Song.fromJson(Map<String, dynamic> j, {String imageBase = _img, String slidePath = ''}) {
    final base = imageBase.isEmpty ? _img : imageBase;
    final slides = switch (j['slideshow']) {
      final List l => l.map(_str),
      final String s => s.split(','),
      _ => const <String>[],
    };
    final path = slidePath.isEmpty ? 'slideshow/720/' : slidePath;
    return Song(
      eventId: _int(j['event_id'] ?? j['event']),
      songId: _str(j['song_id']),
      title: _str(j['title']),
      artist: _str(j['artist']),
      album: _str(j['album']),
      year: _str(j['year']),
      duration: Duration(milliseconds: _int(j['duration'])),
      rating: _double(j['rating'] ?? j['listener_rating']),
      userRating: _int(j['user_rating']),
      cover: _absolute(base, _str(j['cover_large'] ?? j['cover_art'] ?? j['cover'])),
      url: _str(j['gapless_url']),
      slides: [
        for (final s in slides)
          if (s.trim().isNotEmpty) _absolute(base, '$path${s.trim()}.jpg'),
      ],
      isPromo: _str(j['type']) == 'P',
      canSkipTo: j['isPlayableAfterSkip'] != false,
    );
  }

  /// Only what the liked list needs.
  Map<String, dynamic> toJson() => {
    'song_id': songId,
    'title': title,
    'artist': artist,
    'album': album,
    'year': year,
    'rating': rating,
    if (userRating > 0) 'user_rating': userRating,
    'cover_large': cover,
  };
}

class Playlist {
  const Playlist(this.songs, this.startIndex, this.startPosition);

  final List<Song> songs;
  final int startIndex;
  final Duration startPosition;

  factory Playlist.fromJson(Map<String, dynamic> j) {
    final songs = [
      for (final s in (j['songs'] as List? ?? const []))
        Song.fromJson(
          (s as Map).cast<String, dynamic>(),
          imageBase: _str(j['image_base']),
          slidePath: _str(j['slideshow_path']),
        ),
    ].where((s) => s.url.isNotEmpty).toList();
    final resume = (j['resume_position'] as Map?) ?? const {};
    final index = _int(resume['songs_index']);
    final valid = index >= 0 && index < songs.length;
    return Playlist(
      songs,
      valid ? index : 0,
      Duration(milliseconds: valid ? _int(resume['position_millis']) : 0),
    );
  }
}

class SongDetails {
  const SongDetails({
    this.lyrics = '',
    this.bio = '',
    this.artistImage = '',
    this.rating = '',
    this.votes = 0,
    this.distribution = const [],
    this.comments = 0,
  });

  final String lyrics;
  final String bio;
  final String artistImage;
  final String rating;
  final int votes;

  /// Votes for each score from 1 to 10.
  final List<int> distribution;

  /// How many listener comments there are.
  final int comments;

  factory SongDetails.fromJson(Map<String, dynamic> j) {
    final dist = j['ratings_dist'];
    final description = RegExp(r'<div class="wiki_description">([\s\S]*)</div>')
        .firstMatch(_str(j['wiki_html']))
        ?.group(1);
    return SongDetails(
      lyrics: plainText(_str(j['lyrics'])),
      bio: plainText(description ?? ''),
      artistImage: _str(j['artist_image']),
      rating: _str(j['avg_rating']),
      votes: _int(j['ratings_num']),
      distribution: dist is List ? dist.map(_int).toList() : const [],
      comments: _int(j['total_comments']),
    );
  }
}

/// Turns the small amount of HTML the API returns into readable text.
String plainText(String html) =>
    decodeEntities(htmlLines(html).replaceAll(RegExp(r'<[^>]+>'), ''))
        .replaceAll('\r', '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

/// Makes line breaks out of the tags that stand for them.
String htmlLines(String html) => html
    .replaceAll(RegExp(r'\r?\n?\s*<br\s*/?>\s*?\r?\n?', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'</p>\s*', caseSensitive: false), '\n\n');

String decodeEntities(String text) {
  const entities = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '};
  return text.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|\w+);'), (m) {
    final e = m[1]!;
    if (!e.startsWith('#')) return entities[e] ?? m[0]!;
    final code = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
    return code == null || code > 0x10FFFF ? m[0]! : String.fromCharCode(code);
  });
}
