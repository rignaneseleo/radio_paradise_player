import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_paradise_player/models.dart';
import 'package:radio_paradise_player/song_links.dart';

void main() {
  test('shares title, artist, album and link', () {
    const s = Song(
      eventId: 1,
      songId: '42',
      title: 'Tide',
      artist: 'The Lanterns',
      album: 'Harbour',
      year: '1998',
    );
    expect(
      SongLinks.shareText(s),
      'Tide by The Lanterns\nHarbour · 1998\nhttps://radioparadise.com/music/song/42',
    );
  });

  test('apps used most come first, the others keep their order', () {
    final apps = [
      for (final p in ['a', 'b', 'c', 'd', 'e'])
        MusicApp(package: p, activity: '', name: p, icon: Uint8List(0)),
    ];
    final sorted = SongLinks.mostUsedFirst(apps, {'e': 2, 'c': 5, 'b': 2, 'gone': 9});
    expect([for (final a in sorted) a.package], ['c', 'b', 'e', 'a', 'd']);
  });

  test('searches without guest notes', () {
    expect(SongLinks.searchTitle('Tide (w/ Ann Lee)'), 'Tide');
    expect(SongLinks.searchTitle('Tide (Live)'), 'Tide (Live)');
    expect(SongLinks.searchTitle('(w/ Ann)'), '(w/ Ann)');
  });
}
