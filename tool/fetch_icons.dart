import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Downloads the Untitled UI icons the app uses into assets/icons.
///
///     dart run tool/fetch_icons.dart
///
/// The icons are free to use in an app, but their licence does not allow
/// redistributing the files, so they are not in this repository.
const version = '0.0.23';
const sha512Base64 =
    'WoBtPCXaxweF0RXS9IuqgEeJkBmT7A9SszPHB+vQJOxeAl0hDTFXHlWXsooYniXQ0JmP4+7RADdhWb39GWFT8g==';

/// Our name: (their name, filled).
const icons = {
  'back': ('ArrowLeft', false),
  'check': ('Check', false),
  'chevron_down': ('ChevronDown', false),
  'close': ('XClose', false),
  'comments': ('MessageTextSquare01', false),
  'external': ('LinkExternal01', false),
  'heart': ('Heart', false),
  'heart_fill': ('Heart', true),
  'lyrics': ('Microphone01', false),
  'menu': ('Menu01', false),
  'moon': ('Moon01', false),
  'photo': ('Image01', false),
  'play': ('Play', true),
  'queue': ('List', false),
  'share': ('Share01', false),
  'skip_next': ('SkipForward', true),
  'skip_prev': ('SkipBack', true),
  'thumbs_down': ('ThumbsDown', false),
  'thumbs_up': ('ThumbsUp', false),
  'trash': ('Trash01', false),
  'user': ('User01', false),
  'user_fill': ('User01', true),
};

Future<void> main() async {
  final out = Directory.fromUri(Platform.script.resolve('../assets/icons/'))..createSync(recursive: true);
  final temp = Directory.systemTemp.createTempSync('icons');
  try {
    final bytes = await _download('https://registry.npmjs.org/@untitledui/icons/-/icons-$version.tgz');
    if (base64.encode(sha512.convert(bytes).bytes) != sha512Base64) {
      throw const FormatException('The icon package does not match its checksum');
    }
    File('${temp.path}/icons.tgz').writeAsBytesSync(bytes);
    final tar = await Process.run('tar', ['-xzf', 'icons.tgz'], workingDirectory: temp.path);
    if (tar.exitCode != 0) throw ProcessException('tar', const [], '${tar.stderr}', tar.exitCode);

    for (final MapEntry(key: name, value: (source, filled)) in icons.entries) {
      final js = File('${temp.path}/package/dist/$source.js').readAsStringSync();
      File.fromUri(out.uri.resolve('$name.svg')).writeAsStringSync(_svg(js, filled: filled));
    }
    File('${temp.path}/package/LICENSE').copySync(out.uri.resolve('LICENSE.txt').toFilePath());
    stdout.writeln('${icons.length} icons saved to assets/icons');
  } finally {
    temp.deleteSync(recursive: true);
  }
}

Future<List<int>> _download(String url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(Uri.parse(url))).close();
    if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    return await response.expand((chunk) => chunk).toList();
  } finally {
    client.close();
  }
}

/// The package holds React components. This keeps only their shapes.
String _svg(String js, {required bool filled}) {
  final shapes = RegExp(r'createElement\("(\w+)",\{([^}]*)\}')
      .allMatches(js)
      .where((m) => m[1] != 'svg')
      .map((m) {
        final attributes = RegExp(r'(\w+):"([^"]*)"').allMatches(m[2]!).map((a) => '${a[1]}="${a[2]}"');
        return '<${m[1]} ${attributes.join(' ')}/>';
      });
  if (shapes.isEmpty) throw const FormatException('No shapes found in the icon');
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="${filled ? '#000' : 'none'}" '
      'stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${shapes.join()}</svg>\n';
}
