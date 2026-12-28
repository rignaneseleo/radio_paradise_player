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

  Quality get quality => Quality.fromCode(_prefs.getInt('quality'));
  set quality(Quality q) {
    _prefs.setInt('quality', q.code);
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
    _prefs.setString('liked', jsonEncode([for (final l in _liked) l.toJson()]));
    notifyListeners();
  }
}
