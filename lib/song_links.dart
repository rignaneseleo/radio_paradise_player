import 'package:flutter/services.dart';

import 'brand.dart';
import 'models.dart';

/// An installed music app that can look up a song by name.
class MusicApp {
  const MusicApp({required this.package, required this.activity, required this.name, required this.icon});

  final String package;
  final String activity;
  final String name;
  final Uint8List icon;
}

/// Takes a song out of this app: to a friend, or to another music app.
class SongLinks {
  static const _channel = MethodChannel('song_links');

  static String shareText(Song s) => [
    '${s.title} by ${s.artist}',
    if (s.albumLine.isNotEmpty) s.albumLine,
    if (s.hasDetails) '${Brand.songUrl}${s.songId}',
  ].join('\n');

  /// Without the station's guest notes, as in "Song (w/ Someone)", which other catalogues don't use.
  static String searchTitle(String title) {
    final plain = title.replaceAll(RegExp(r'\s*[(\[]w/[^)\]]*[)\]]', caseSensitive: false), '').trim();
    return plain.isEmpty ? title : plain;
  }

  static Future<void> share(Song s) =>
      _channel.invokeMethod('share', {'text': shareText(s), 'title': '${s.title} by ${s.artist}'});

  static Future<List<MusicApp>> musicApps() async => [
    for (final a in await _channel.invokeListMethod<Map<dynamic, dynamic>>('musicApps') ?? const [])
      MusicApp(
        package: a['package'] as String,
        activity: a['activity'] as String,
        name: a['name'] as String,
        icon: a['icon'] as Uint8List,
      ),
  ];

  /// The apps the listener opens most come first. The others keep their order.
  static List<MusicApp> mostUsedFirst(List<MusicApp> apps, Map<String, int> opens) {
    final used = apps.where((a) => opens.containsKey(a.package)).toList();
    final order = {for (final (i, a) in used.indexed) a.package: i};
    used.sort((a, b) {
      final byUse = opens[b.package]!.compareTo(opens[a.package]!);
      return byUse != 0 ? byUse : order[a.package]!.compareTo(order[b.package]!);
    });
    return [...used, ...apps.where((a) => !opens.containsKey(a.package))];
  }

  /// False when the app could not be opened.
  static Future<bool> openIn(MusicApp app, Song s) async =>
      await _channel.invokeMethod<bool>('openIn', {
        'package': app.package,
        'activity': app.activity,
        'title': searchTitle(s.title),
        'artist': s.artist,
        'album': s.album,
      }) ??
      false;
}
