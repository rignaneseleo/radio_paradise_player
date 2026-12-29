import 'dart:async';
import 'dart:isolate';

import 'song_server.dart';

/// Runs [SongServer] on its own thread, so drawing the screen never holds up the music.
class SongServerIsolate implements SongSource {
  Future<_Worker>? _worker;

  @override
  Future<List<Uri>> addresses(List<Uri> urls) async {
    final reply = ReceivePort();
    try {
      final worker = await (_worker ??= _Worker.start());
      worker.send(_Addresses(urls, reply.sendPort));
      return await reply.first.timeout(const Duration(seconds: 3)) as List<Uri>;
    } catch (_) {
      // Only an optimisation: the station's own addresses work too.
      return urls;
    } finally {
      reply.close();
    }
  }

  @override
  void prepare(List<Uri> urls, {required int bytes, Iterable<Uri> keep = const []}) =>
      _send(_Prepare(urls, bytes, keep.toList()));

  @override
  void clear() => _send(const _Clear());

  @override
  Future<void> close() async {
    final worker = _worker;
    _worker = null;
    try {
      (await worker)?.isolate.kill();
    } catch (_) {
      // It never started.
    }
  }

  void _send(_Message message) {
    _worker?.then((w) => w.send(message)).ignore();
  }
}

class _Worker {
  const _Worker(this.isolate, this._port);

  final Isolate isolate;
  final SendPort _port;

  void send(_Message message) => _port.send(message);

  static Future<_Worker> start() async {
    final ready = ReceivePort();
    try {
      final isolate = await Isolate.spawn(_run, ready.sendPort, debugName: 'songs', errorsAreFatal: false);
      return _Worker(isolate, await ready.first as SendPort);
    } finally {
      ready.close();
    }
  }

  static void _run(SendPort ready) {
    final server = SongServer();
    final inbox = ReceivePort();
    ready.send(inbox.sendPort);
    inbox.listen((message) async {
      switch (message as _Message) {
        case _Addresses(:final urls, :final reply):
          reply.send(await server.addresses(urls));
        case _Prepare(:final urls, :final bytes, :final keep):
          server.prepare(urls, bytes: bytes, keep: keep);
        case _Clear():
          server.clear();
      }
    });
  }
}

sealed class _Message {
  const _Message();
}

class _Addresses extends _Message {
  const _Addresses(this.urls, this.reply);

  final List<Uri> urls;
  final SendPort reply;
}

class _Prepare extends _Message {
  const _Prepare(this.urls, this.bytes, this.keep);

  final List<Uri> urls;
  final int bytes;
  final List<Uri> keep;
}

class _Clear extends _Message {
  const _Clear();
}
