# Contributing

Bug reports, fixes and DAC reports are all welcome. For a bigger change, open an issue first so we can agree
on it before you spend time.

## Set up

```sh
flutter pub get
dart run tool/fetch_icons.dart
flutter run
```

## Before a pull request

CI runs the same checks:

```sh
dart format .
flutter analyze
flutter test
```

- Keep pull requests to one topic, and add a test when you change how playback behaves.
- Icons come from [Untitled UI](https://www.untitledui.com/icons), not Material. Add new ones to the list in
  `tool/fetch_icons.dart` and do not commit the files.
- Do not add code, artwork or keys from the official Radio Paradise apps, or real lyrics and artist texts in
  test data.
- Do not add anything that loads the station's servers harder than normal listening.
- By contributing, you agree that your work is released under the [GPL-3.0](LICENSE).
