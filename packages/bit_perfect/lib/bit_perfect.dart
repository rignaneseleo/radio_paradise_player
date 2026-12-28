import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum OutputKind { usb, bluetooth, wired, speaker, other }

/// Where the sound goes, and what Android can do with it.
@immutable
class AudioOutput {
  const AudioOutput({
    this.kind = OutputKind.other,
    this.name = '',
    this.supported = false,
    this.offered = false,
    this.active = false,
  });

  final OutputKind kind;
  final String name;

  /// The phone runs Android 14 or later.
  final bool supported;

  /// The connected USB device takes untouched 44.1 kHz, 16-bit stereo.
  final bool offered;

  /// Android has accepted bit-perfect mode for the current output.
  final bool active;

  static AudioOutput fromMap(Map<Object?, Object?> m) => AudioOutput(
    kind: OutputKind.values.asNameMap()[m['kind']] ?? OutputKind.other,
    name: m['name'] as String? ?? '',
    supported: m['supported'] == true,
    offered: m['offered'] == true,
    active: m['active'] == true,
  );
}

/// Talks to Android. Does nothing useful on other platforms.
class BitPerfect {
  BitPerfect() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged?.call(AudioOutput.fromMap(call.arguments as Map));
    });
  }

  static const _channel = MethodChannel('bit_perfect');

  /// Called when a device is connected or removed.
  void Function(AudioOutput)? onChanged;

  /// Turns bit-perfect mode on or off, also for USB devices connected later.
  Future<AudioOutput> request(bool on) => _call('request', on);

  Future<AudioOutput> output() => _call('output');

  Future<AudioOutput> _call(String method, [Object? argument]) async {
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>(method, argument);
      return map == null ? const AudioOutput() : AudioOutput.fromMap(map);
    } on PlatformException catch (e) {
      debugPrint('bit_perfect: $e');
      return const AudioOutput();
    } on MissingPluginException {
      return const AudioOutput();
    }
  }
}
