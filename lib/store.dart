import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Settings and liked songs, kept on the device.
class Store extends ChangeNotifier {
  Store(this._prefs) {
    try {
      _liked = [
        for (final s in jsonDecode(_prefs.getString('liked') ?? '[]') as List)
          Song.fromJson((s as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      _liked = [];
    }
    // Lossless was the default before version 1.7. Bit-perfect output still needs it.
    if (!_prefs.containsKey('quality') && bitPerfect) _prefs.setInt('quality', Quality.flac.code);
  }

  final SharedPreferences _prefs;
  late List<Song> _liked;

  String get playerId {
    var id = _prefs.getString('player_id');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
      _prefs.setString('player_id', id);
    }
    return id;
  }

  /// The quality the listener picked. Null means Auto, which follows the connection.
  Quality? get quality => Quality.fromCode(_prefs.getInt('quality'));
  set quality(Quality? q) {
    _prefs.setInt('quality', q?.code ?? 0);
    notifyListeners();
  }

  /// Off until asked for: where roaming is free, people expect the music to go on.
  bool get noRoaming => _prefs.getBool('no_roaming') ?? false;
  set noRoaming(bool v) {
    _prefs.setBool('no_roaming', v);
    notifyListeners();
  }

  /// Off until asked for: it can bypass the phone's volume control.
  bool get bitPerfect => _prefs.getBool('bit_perfect') ?? false;
  set bitPerfect(bool v) {
    _prefs.setBool('bit_perfect', v);
    notifyListeners();
  }

  bool get showPhotos => _prefs.getBool('photos') ?? true;
  set showPhotos(bool v) {
    _prefs.setBool('photos', v);
    notifyListeners();
  }

  /// Package name to how often a song was opened in that app.
  Map<String, int> get appOpens => _counts('app_opens');
  void countAppOpen(String package) {
    final opens = appOpens;
    _prefs.setString('app_opens', jsonEncode(opens..[package] = (opens[package] ?? 0) + 1));
  }

  String? get lastChannel => _prefs.getString('channel');
  set lastChannel(String? id) => id == null ? _prefs.remove('channel') : _prefs.setString('channel', id);

  /// The last channel list, so the app opens instantly and works on bad networks.
  List<Channel> get cachedChannels {
    try {
      return [
        for (final c in jsonDecode(_prefs.getString('channels') ?? '[]') as List)
          Channel.fromJson((c as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      return [];
    }
  }

  set cachedChannels(List<Channel> list) =>
      _prefs.setString('channels', jsonEncode([for (final c in list) c.toJson()]));

  List<Song> get liked => List.unmodifiable(_liked);

  bool isLiked(Song s) => _liked.any((l) => l.songId == s.songId);

  void toggleLike(Song s) {
    if (!s.hasDetails) return;
    _liked = isLiked(s) ? _liked.where((l) => l.songId != s.songId).toList() : [s, ..._liked];
    _saveLiked();
  }

  /// Adds songs liked elsewhere, below the ones already here.
  void addLiked(Iterable<Song> songs) {
    final known = {for (final l in _liked) l.songId};
    final fresh = [
      for (final s in songs)
        if (s.hasDetails && known.add(s.songId)) s,
    ];
    if (fresh.isEmpty) return;
    _liked = [..._liked, ...fresh];
    _saveLiked();
  }

  void _saveLiked() {
    _prefs.setString('liked', jsonEncode([for (final l in _liked) l.toJson()]));
    notifyListeners();
  }

  /// Whose likes these are, so they never end up in someone else's account.
  String? get likesOwner => _prefs.getString('likes_owner');
  set likesOwner(String? id) =>
      id == null ? _prefs.remove('likes_owner') : _prefs.setString('likes_owner', id);

  /// Song id to rating, waiting to be sent to the station.
  Map<String, int> get unsentRatings => _counts('unsent_ratings');
  set unsentRatings(Map<String, int> v) => _prefs.setString('unsent_ratings', jsonEncode(v));

  /// Song id to the rating it had before this app changed it. 0 for none.
  Map<String, int> get earlierRatings => _counts('earlier_ratings');
  set earlierRatings(Map<String, int> v) => _prefs.setString('earlier_ratings', jsonEncode(v));

  /// Songs unliked here. They stay away even if the station still lists them.
  Set<String> get unliked => (_prefs.getStringList('unliked') ?? const []).toSet();
  set unliked(Set<String> v) => _prefs.setStringList('unliked', v.toList());

  Map<String, int> _counts(String key) {
    try {
      return (jsonDecode(_prefs.getString(key) ?? '{}') as Map).cast<String, int>();
    } catch (_) {
      return {};
    }
  }
}
