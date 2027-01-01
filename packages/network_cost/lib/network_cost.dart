import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the current connection costs the listener.
@immutable
class NetworkCost {
  const NetworkCost({this.metered = false, this.roaming = false, this.dataSaver = false});

  /// Mobile data, or a Wi-Fi network marked as metered, such as another phone's hotspot.
  final bool metered;
  final bool roaming;

  /// Android's Data Saver is on and the listener has not exempted this app.
  final bool dataSaver;

  /// Android applies Data Saver to metered connections only.
  bool get restricted => metered && dataSaver;

  static NetworkCost fromMap(Map<Object?, Object?> m) => NetworkCost(
    metered: m['metered'] == true,
    roaming: m['roaming'] == true,
    dataSaver: m['dataSaver'] == true,
  );
}

/// Talks to Android. Reports a free connection on other platforms.
class NetworkMonitor {
  NetworkMonitor() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged?.call(NetworkCost.fromMap(call.arguments as Map));
    });
  }

  static const _channel = MethodChannel('network_cost');

  void Function(NetworkCost)? onChanged;

  Future<NetworkCost> status() async {
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>('status');
      return map == null ? const NetworkCost() : NetworkCost.fromMap(map);
    } on PlatformException catch (e) {
      debugPrint('network_cost: $e');
      return const NetworkCost();
    } on MissingPluginException {
      return const NetworkCost();
    }
  }

  /// Opens the system page where this app can be exempted from Data Saver.
  Future<void> openDataSettings() async {
    try {
      await _channel.invokeMethod<void>('openDataSettings');
    } on PlatformException catch (e) {
      debugPrint('network_cost: $e');
    } on MissingPluginException {
      // Android only.
    }
  }
}
