import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_paradise_player/models.dart';
import 'package:radio_paradise_player/ui/artwork.dart';

Map<String, dynamic> fixture(String name) =>
    (jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map).cast<String, dynamic>();

void main() {
  test('playlist keeps order, live position and full image urls', () {
    final p = Playlist.fromJson(fixture('gapless'));
    expect(p.songs, isNotEmpty);
    final s = p.songs[p.startIndex];
    expect(s.title, 'Song 1');
    expect(s.artist, 'Artist 1');
    expect(p.startPosition, const Duration(milliseconds: 23000));
    expect(s.cover, startsWith('https://img.radioparadise.com/covers/l/'));
    expect(s.slides.first, matches(r'^https://img\.radioparadise\.com/slideshow/720/\d+\.jpg$'));
    expect(s.url, endsWith('.flac'));
    final promo = p.songs.firstWhere((s) => s.isPromo);
    expect(promo.canSkipTo, isFalse);
  });

  test('song details become plain text', () {
    final d = SongDetails.fromJson(fixture('song'));
    expect(d.lyrics.split('\n')[1], 'Second line of the test');
    expect(d.lyrics, isNot(contains('<')));
    expect(d.bio, startsWith('Test Artist is not a real band.'));
    expect(d.distribution, hasLength(10));
  });

  test('an empty playlist does not break', () {
    final p = Playlist.fromJson({
      'songs': [],
      'resume_position': {'songs_index': 0, 'position_millis': 9},
    });
    expect(p.songs, isEmpty);
    expect(p.startPosition, Duration.zero);
  });

  test('plainText decodes entities and survives bad ones', () {
    expect(
      plainText('Rock &amp; Roll<br />it&#39;s &bogus; &#99999999;'),
      "Rock & Roll\nit's &bogus; &#99999999;",
    );
  });

  test('live stream addresses', () {
    const main = Channel(id: '0', title: '', streamName: 'main-mix');
    const rock = Channel(id: '2', title: '', streamName: 'rock');
    expect(main.liveUrl(Quality.flac), 'https://stream.radioparadise.com/flac');
    expect(main.liveUrl(Quality.high), 'https://stream.radioparadise.com/aac-320');
    expect(rock.liveUrl(Quality.standard), 'https://stream.radioparadise.com/rock-128');
  });

  test('a channel keeps its wide picture when saved', () {
    final c = Channel.fromJson(const {
      'chan': '0',
      'title': 'The Main Mix',
      'banner_url': 'https://x.test/b.jpg',
    });
    expect(Channel.fromJson(c.toJson()).banner, 'https://x.test/b.jpg');
    expect(c.about, isNotEmpty);
    expect(Channel.fromJson(const {'chan': '777'}).about, isEmpty);
  });

  test('a banner is shaded with a dark version of its left side', () {
    // Two rows: bright blue on the left, white on the right.
    const row = [60, 120, 255, 255, 255, 255, 255, 255];
    final shade = shadeOf([...row, ...row], 2);
    expect(shade.b, greaterThan(shade.r));
    expect(shade.computeLuminance(), lessThan(0.05));
    expect(shadeOf(const [], 2), blankColor);
  });

  test('finds the channel in a voice request', () {
    final channels = [
      for (final (id, title) in const [
        ('0', 'The Main Mix'),
        ('1', 'Mellow Mix'),
        ('2', 'RockIt!'),
        ('3', 'The Globe'),
        ('13', 'ParaSoul'),
        ('2050', 'Radio 2050'),
      ])
        Channel(id: id, title: title, streamName: ''),
    ];
    String? find(String q) => channelNamed(q, channels)?.id;
    expect(find('main mix'), '0');
    expect(find('the Mellow Mix on Radio Paradise'), '1');
    expect(find('rock it'), '2');
    expect(find('rock'), '2');
    expect(find('globe'), '3');
    expect(find('para soul'), '13');
    expect(find('radio 2050'), '2050');
    expect(find('radio paradise'), isNull);
    expect(find('the mix'), isNull);
    expect(find(''), isNull);
    expect(find('Hey Jude'), isNull);
  });
}
