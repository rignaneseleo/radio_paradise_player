import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'api.dart';
import 'brand.dart';
import 'player.dart';
import 'store.dart';
import 'ui/player_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    for (final (name, path) in const [
      ('Untitled UI Icons', 'assets/icons/LICENSE.txt'),
      ('Figtree', 'assets/licences/Figtree-OFL.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString(path));
    }
  });
  final store = Store(await SharedPreferences.getInstance());
  final api = RadioApi(playerId: store.playerId);
  final account = Account(api, store);
  final radio = await AudioService.init(
    builder: () => RadioHandler(api, store, onLike: account.toggleLike),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationIcon: 'drawable/ic_stat_radio',
      androidNotificationOngoing: true,
      // Channels as a grid of pictures in Android Auto.
      androidBrowsableRootExtras: {
        AndroidContentStyle.supportedKey: true,
        AndroidContentStyle.playableHintKey: AndroidContentStyle.gridItemHintValue,
      },
    ),
  );
  radio.init();
  unawaited(account.init());
  runApp(RadioApp(radio: radio, store: store, api: api, account: account));
}

/// Makes the four app-wide objects available to every widget.
class Scope extends InheritedWidget {
  const Scope({
    super.key,
    required this.radio,
    required this.store,
    required this.api,
    required this.account,
    required super.child,
  });

  final RadioHandler radio;
  final Store store;
  final RadioApi api;
  final Account account;

  static Scope of(BuildContext context) => context.getInheritedWidgetOfExactType<Scope>()!;

  @override
  bool updateShouldNotify(Scope old) => false;
}

class RadioApp extends StatelessWidget {
  const RadioApp({
    super.key,
    required this.radio,
    required this.store,
    required this.api,
    required this.account,
  });

  final RadioHandler radio;
  final Store store;
  final RadioApi api;
  final Account account;

  @override
  Widget build(BuildContext context) => Scope(
    radio: radio,
    store: store,
    api: api,
    account: account,
    child: MaterialApp(
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: const PlayerScreen(),
    ),
  );
}
