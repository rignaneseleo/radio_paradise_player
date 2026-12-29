import 'models.dart';

enum CommentOrder {
  popular('most_popular', 'Most popular'),
  newest('newest', 'Newest');

  const CommentOrder(this.code, this.label);

  /// Value of the API's `order` parameter.
  final String code;
  final String label;
}

class CommentPage {
  const CommentPage(this.comments, {this.total = 0, this.nextOffset});

  final List<Comment> comments;
  final int total;

  /// Where the next page starts, or null after the last one.
  final int? nextOffset;

  factory CommentPage.fromJson(Map<String, dynamic> j) {
    final list = j['comments'];
    final comments = [
      if (list is List)
        for (final c in list) Comment.fromJson((c as Map).cast<String, dynamic>()),
    ];
    return CommentPage(
      comments,
      total: int.tryParse('${j['total_comments']}') ?? comments.length,
      nextOffset: j['more_comments'] == true && comments.isNotEmpty
          ? int.tryParse('${j['more_offset']}')
          : null,
    );
  }
}

class Comment {
  const Comment({
    required this.id,
    required this.author,
    this.age = '',
    this.up = 0,
    this.down = 0,
    this.body = const [],
  });

  final String id;
  final String author;

  /// As the station words it, such as "6 years ago".
  final String age;
  final int up;
  final int down;
  final List<CommentBlock> body;

  factory Comment.fromJson(Map<String, dynamic> j) => Comment(
    id: '${j['cid']}',
    author: decodeEntities('${j['username'] ?? ''}').trim(),
    age: '${j['posted_time'] ?? ''}'.trim(),
    up: int.tryParse('${j['upvotes']}') ?? 0,
    down: int.tryParse('${j['downvotes']}') ?? 0,
    body: parseComment('${j['message'] ?? ''}'),
  );
}

/// Text at one level of quoting.
class CommentBlock {
  const CommentBlock(this.runs, {this.depth = 0});

  final List<CommentRun> runs;

  /// 0 for the author's own words, 1 for a quote, 2 for a quote in a quote.
  final int depth;

  String get text => runs.map((r) => r.text).join();
}

class CommentRun {
  const CommentRun(this.text, {this.bold = false, this.italic = false, this.emoji = ''});

  final String text;
  final bool bold;
  final bool italic;

  /// Address of one of the station's own smileys. [text] then holds its name.
  final String emoji;
}

const _emojiBase = 'https://img.radioparadise.com/emoji/';

/// Reads the HTML of a comment. Keeps quotes, bold, italics and the station's smileys.
/// Pictures from other sites are only mentioned, so reading comments contacts nobody else.
List<CommentBlock> parseComment(String html) {
  final blocks = <CommentBlock>[];
  var runs = <CommentRun>[];
  // One entry for each open div: whether it is a quote.
  final divs = <bool>[];
  var bold = 0;
  var italic = 0;

  void close() {
    final trimmed = _trim(runs);
    if (trimmed.isNotEmpty) blocks.add(CommentBlock(trimmed, depth: divs.where((q) => q).length));
    runs = [];
  }

  void add(String raw) {
    final text = decodeEntities(raw).replaceAll('\r', '');
    if (text.isNotEmpty) runs.add(CommentRun(text, bold: bold > 0, italic: italic > 0));
  }

  final source = htmlLines(html);
  var at = 0;
  for (final m in RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>').allMatches(source)) {
    add(source.substring(at, m.start));
    at = m.end;
    final opens = m[1]!.isEmpty;
    final step = opens ? 1 : -1;
    switch (m[2]!.toLowerCase()) {
      case 'b' || 'strong':
        bold = (bold + step).clamp(0, 99);
      case 'i' || 'em':
        italic = (italic + step).clamp(0, 99);
      case 'div' || 'blockquote':
        close();
        if (opens) {
          divs.add(m[2]!.toLowerCase() == 'blockquote' || RegExp(r'''class=["']?quote''').hasMatch(m[3]!));
        } else if (divs.isNotEmpty) {
          divs.removeLast();
        }
      case 'img':
        final src = RegExp(r'''src=["']([^"']+)''').firstMatch(m[3]!)?[1] ?? '';
        if (src.startsWith(_emojiBase)) {
          final name = src.substring(_emojiBase.length).replaceAll(RegExp(r'^icon_|\.\w+$'), '');
          runs.add(CommentRun(name, emoji: src));
        } else {
          runs.add(const CommentRun('[picture]', italic: true));
        }
    }
  }
  add(source.substring(at));
  close();
  return blocks;
}

/// Drops the empty lines around a block and the piles of them inside.
List<CommentRun> _trim(List<CommentRun> runs) {
  final out = <CommentRun>[];
  // What ends the text so far. Starts as a line break, so leading space goes.
  var before = '\n\n';
  for (final r in runs) {
    if (r.emoji.isNotEmpty) {
      out.add(r);
      before = '';
      continue;
    }
    var text = (before + r.text)
        .replaceAll(RegExp(r'[ \t]*\n[ \t]*'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
    text = text.substring(before.length);
    if (text.isEmpty) continue;
    out.add(CommentRun(text, bold: r.bold, italic: r.italic));
    before = RegExp(r'\n{0,2}$').stringMatch(before + text) ?? '';
  }
  while (out.isNotEmpty && out.last.emoji.isEmpty) {
    final last = out.removeLast();
    final text = last.text.trimRight();
    if (text.isEmpty) continue;
    out.add(CommentRun(text, bold: last.bold, italic: last.italic));
    break;
  }
  return out;
}
