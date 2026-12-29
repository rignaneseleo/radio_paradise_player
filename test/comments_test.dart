import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:radio_paradise_player/api.dart';
import 'package:radio_paradise_player/comments.dart';

void main() {
  test('quotes, styles and smileys survive, the rest becomes text', () {
    final blocks = parseComment(
      '<strong>someone wrote:</strong><div class="quote"><br /><br />First &amp; foremost<br /></div>'
      '<br />I like <em>this</em> one <img title="x" src="https://img.radioparadise.com/emoji/icon_yes.gif" />'
      '<a href="https://example.com">link</a><img src="https://example.com/a.jpg"><br /><br /><br />Bye<br />',
    );
    expect(blocks.map((b) => b.depth), [0, 1, 0]);
    expect(blocks[0].runs.single.bold, isTrue);
    expect(blocks[1].text, 'First & foremost');
    expect(blocks[2].text, 'I like this one yeslink[picture]\n\nBye');
    expect(blocks[2].runs.singleWhere((r) => r.text == 'this').italic, isTrue);
    expect(blocks[2].runs.singleWhere((r) => r.emoji.isNotEmpty).emoji, endsWith('icon_yes.gif'));
  });

  test('quotes in quotes, and broken HTML', () {
    final nested = parseComment('<div class="quote">a<div class="quote">b</div>c</div>d');
    expect(nested.map((b) => (b.text, b.depth)), [('a', 1), ('b', 2), ('c', 1), ('d', 0)]);
    expect(parseComment('</div></em>I <3 it').single.text, 'I <3 it');
    expect(parseComment('<br /> <br />'), isEmpty);
  });

  test('reads as a visitor, never with the listener\'s session, and renews an old one', () async {
    final cookies = <String?>[];
    var visits = 0;
    final api = RadioApi(
      playerId: 't',
      client: MockClient((r) async {
        if (r.url.path == '/api/auth') {
          visits++;
          return http.Response(
            '{}',
            200,
            headers: {'set-cookie': 'C_user_id=$visits; path=/,C_passwd=deleted'},
          );
        }
        cookies.add(r.headers['Cookie']);
        // The first session is only good for one page.
        if (visits == 1 && cookies.length > 1) return http.Response('cookie auth failure', 200);
        return http.Response(
          jsonEncode({
            'total_comments': '3',
            'more_comments': cookies.length == 1,
            'more_offset': 20,
            'comments': [
              {
                'cid': 'a',
                'username': 'Listener',
                'posted_time': '6 years ago',
                'upvotes': 18,
                'message': 'Hi',
              },
            ],
          }),
          200,
        );
      }),
    )..session = {'C_user_id': '7', 'C_passwd': 'secret'};

    final first = await api.comments('1');
    expect((first.total, first.nextOffset, first.comments.single.up), (3, 20, 18));
    final second = await api.comments('1', offset: 20);
    expect(second.nextOffset, isNull);
    expect(cookies, ['C_user_id=1', 'C_user_id=1', 'C_user_id=2']);
  });
}
