import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'models.dart';
import 'store.dart';

/// The listener's Radio Paradise account, which is optional.
///
/// The station has no "like". Saving a song there means rating it, so a like
/// becomes a rating. Likes always work on the phone first. Ratings that can't
/// be sent wait for the next chance.
class Account extends ChangeNotifier {
  Account(this._api, this._store, {FlutterSecureStorage? secrets})
    : _secrets = secrets ?? const FlutterSecureStorage();

  /// "Most Excellent" on the station's scale.
  static const likeRating = 8;

  /// From here up ("Quite Likeable") a rating counts as a like.
  static const likedFrom = 7;

  static const _key = 'session';
  static const _page = 50;

  final RadioApi _api;
  final Store _store;
  final FlutterSecureStorage _secrets;

  Future<void>? _sending;

  bool get signedIn => _api.session.isNotEmpty;

  /// The station stopped accepting the sign-in, so likes wait on the phone.
  bool get expired => _expired;
  bool _expired = false;

  String get username {
    final name = _api.session['C_username'] ?? '';
    try {
      return Uri.decodeQueryComponent(name);
    } catch (_) {
      return name;
    }
  }

  /// Restores the last session and catches up.
  Future<void> init() async {
    try {
      final saved = await _secrets.read(key: _key);
      if (saved == null) return;
      _api.session = (jsonDecode(saved) as Map).cast<String, String>();
    } catch (_) {
      // The key is gone, for example after moving to a new phone.
      return;
    }
    notifyListeners();
    try {
      final fresh = await _api.refreshSession();
      if (fresh != null && signedIn) await _keep(fresh);
    } catch (_) {
      // The old session may still work.
    }
    await sync();
  }

  /// False when the name or password is wrong. Throws when the station can't be reached.
  Future<bool> signIn(String username, String password) async {
    final session = await _api.signIn(username, password);
    if (session == null) return false;
    final id = session['C_user_id'];
    if (_store.likesOwner != null && _store.likesOwner != id) {
      // Someone else's likes stay on the phone, but don't go to this account.
      _store.unsentRatings = {};
      _store.earlierRatings = {};
      _store.unliked = {};
      _store.likesOwner = id;
    }
    await _keep({'C_username': Uri.encodeQueryComponent(username), ...session});
    _expired = false;
    notifyListeners();
    unawaited(sync());
    return true;
  }

  /// Likes stay on the phone.
  Future<void> signOut() async {
    _api.session = const {};
    _expired = false;
    notifyListeners();
    await _secrets.delete(key: _key);
  }

  Future<void> _keep(Map<String, String> session) async {
    _api.session = session;
    try {
      await _secrets.write(key: _key, value: jsonEncode(session));
    } catch (_) {
      // Signed in until the app closes.
    }
  }

  void toggleLike(Song song) {
    if (!song.hasDetails) return;
    _store.toggleLike(song);
    final liked = _store.isLiked(song);
    final unliked = _store.unliked;
    _store.unliked = liked ? (unliked..remove(song.songId)) : (unliked..add(song.songId));
    // Also after signing out, so the account catches up on the next sign-in.
    if (!signedIn && _store.likesOwner == null) return;
    liked ? _rateLiked(song) : _rateUnliked(song);
    unawaited(_send());
  }

  void _rateLiked(Song song) {
    final id = song.songId;
    final earlier = _store.earlierRatings;
    final unsent = _store.unsentRatings;
    final before = earlier[id] ?? song.userRating;
    // A song the listener already rated high keeps that rating.
    if (before >= likedFrom) {
      unsent[id] = before;
    } else {
      _store.earlierRatings = earlier..[id] = before;
      unsent[id] = likeRating;
    }
    _store.unsentRatings = unsent;
  }

  void _rateUnliked(Song song) {
    final id = song.songId;
    final earlier = _store.earlierRatings;
    final before = earlier[id] ?? song.userRating;
    // Kept, so liking it again brings the same rating back.
    _store.earlierRatings = earlier..[id] = before;
    _store.unsentRatings = _store.unsentRatings..[id] = before >= likedFrom ? 0 : before;
  }

  /// Gets the likes from the account and sends the ones waiting here. The first
  /// time, that is everything liked before there was an account.
  Future<void> sync() async {
    if (!signedIn) return;
    final session = _api.session;
    await _send();
    try {
      final found = <Song>[];
      for (var offset = 0; offset < 100 * _page; offset += _page) {
        final page = await _api.ratedSongs(from: likedFrom, offset: offset, limit: _page);
        if (session['C_user_id'] != _api.session['C_user_id']) return;
        final known = {for (final s in found) s.songId};
        final fresh = page.where((s) => !known.contains(s.songId)).toList();
        found.addAll(fresh);
        if (page.length < _page || fresh.isEmpty) break;
      }
      final there = {for (final s in found) s.songId};
      if (_store.likesOwner == null) {
        for (final s in _store.liked) {
          if (!there.contains(s.songId)) _rateLiked(s);
        }
        _store.likesOwner = session['C_user_id'];
      }
      final unliked = _store.unliked;
      _store.addLiked(found.where((s) => !unliked.contains(s.songId)));
      await _send();
    } on SignedOut {
      _expire();
    } catch (_) {
      // Tried again the next time the app starts.
    }
  }

  Future<void> _send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    while (signedIn && !_expired) {
      final next = _store.unsentRatings.entries.firstOrNull;
      if (next == null) return;
      try {
        // A refused rating is dropped, or it would hold up the ones after it.
        await _api.rate(next.key, next.value);
      } on SignedOut {
        return _expire();
      } catch (_) {
        return;
      }
      final left = _store.unsentRatings;
      // Unless it changed in the meantime.
      if (left[next.key] == next.value) _store.unsentRatings = left..remove(next.key);
    }
  }

  void _expire() {
    if (!signedIn) return;
    _expired = true;
    notifyListeners();
  }
}
