# Player for Radio Paradise

[![CI](https://github.com/rignaneseleo/radio_paradise_player/actions/workflows/ci.yml/badge.svg)](https://github.com/rignaneseleo/radio_paradise_player/actions/workflows/ci.yml)

A modern Android player for [Radio Paradise](https://radioparadise.com), with lossless sound and bit-perfect
USB output.

> **Unofficial.** Not made, endorsed or supported by Radio Paradise. The station is commercial-free and
> listener-supported: if you like it, [please donate to them](https://radioparadise.com/donate).

<p>
  <img src="docs/images/player.png" width="240" alt="The player">
  <img src="docs/images/quality.png" width="240" alt="Sound quality settings">
</p>

<img src="docs/images/tablet.png" width="640" alt="On a tablet, with the queue in view">

## Features

- Every Radio Paradise channel, joined live, with skip, previous and the list of songs coming up
- Fast skipping: the first seconds of the next songs are already there
- Lossless FLAC by default, or 320k, 128k and 64k AAC to save data
- Bit-perfect output to USB DACs (Android 14+)
- Lyrics, artist info, votes and listener comments, and the station's photo slideshow
- Background play, lock screen and headset controls, and Android Auto browsing
- Sleep timer, by minutes or at the end of the song
- Reconnects and keeps your place after a network drop
- Layouts for phones, tablets and foldables, including half-open ones
- Liked songs, on the phone or in your Radio Paradise account. No ads or analytics
- Share a song, or open it in Spotify, TIDAL, Qobuz, Apple Music or any other installed app that takes
  Android's standard music search

Not included: rating songs from 1 to 10, writing or voting on comments, offline downloads, Chromecast, Radio 2050 episodes.

## Install

Signed APKs are on the [Releases](https://github.com/rignaneseleo/radio_paradise_player/releases) page once a
version is published. Android 8 or later, 64-bit ARM. Until then, build it yourself.

## Build

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later and JDK 21.

```sh
flutter pub get
dart run tool/fetch_icons.dart   # once, see "Third-party parts" below
flutter test
flutter run
```

For an APK: `flutter build apk --release --target-platform android-arm64`. Without a signing key it is signed
with your debug key. See [docs/releasing.md](docs/releasing.md).

## Bit-perfect USB

The station's FLAC is 44.1 kHz, 16-bit stereo. Android normally mixes and often resamples it. With **Menu >
Bit-perfect USB** on, the app asks Android to send the decoded samples to the DAC as they are.

| Output | What you get |
| --- | --- |
| USB DAC, switch on, supported | The original samples, untouched |
| USB DAC, or wired headphones | Lossless, but Android may resample |
| Bluetooth | Compressed again by the Bluetooth codec |

It needs Android 14 and a phone and DAC that offer 44.1 kHz, 16-bit bit-perfect mode. The app checks this and
says so under the switch. **Turn your DAC or amp down first:** the phone's volume buttons can stop working in
this mode, which is why it is off by default.

This part has not been tested on many devices. Reports are welcome, working or not: use the
[DAC report](https://github.com/rignaneseleo/radio_paradise_player/issues/new?template=dac_report.yml) form.

## Privacy

The app only talks to Radio Paradise servers. It sends a random ID made on first start, which the station's
playlist API needs, and does not report what you play. Settings stay on the phone, and so do liked songs unless
you sign in.

Signing in to a Radio Paradise account is optional. Your password goes to the station once and is not kept. The
session the station gives back is stored encrypted. While you are signed in, each like is saved in your account
as a rating of 8 out of 10, because the station has no separate way to save songs. It never lowers a rating of
7 or more that you gave before.

"Open in" hands the song's title, artist and album to the app you pick, and nothing before you do.

## How it works

- [docs/architecture.md](docs/architecture.md): where things are in the code
- [docs/station-api.md](docs/station-api.md): the station API as the app uses it
- [docs/releasing.md](docs/releasing.md): signing and releases

Contributions are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Third-party parts

- **Icons:** [Untitled UI](https://www.untitledui.com/license). Free to use in apps, but the files can't be
  redistributed, so `tool/fetch_icons.dart` downloads them instead of keeping them here.
- **Fonts:** Bricolage Grotesque and Instrument Sans, SIL Open Font License, in `assets/licences`.
- **Music, covers, photos and song info** belong to Radio Paradise and their owners. They are loaded while the
  app runs and are not part of this repository. "Radio Paradise" is the station's name, used here only to say
  what the app plays.
