# Player for Radio Paradise

[![CI](https://github.com/rignaneseleo/radio_paradise_player/actions/workflows/ci.yml/badge.svg)](https://github.com/rignaneseleo/radio_paradise_player/actions/workflows/ci.yml)

Radio Paradise on Android, with lossless sound, instant skipping and a screen that takes its colours from the
station's photos.

> [!IMPORTANT]
> **This is an unofficial app.** It is an independent fan project, not made, endorsed or supported by
> [Radio Paradise](https://radioparadise.com). The station is commercial-free and paid for by its listeners: if
> you enjoy it, [please donate to them](https://radioparadise.com/donate). They also have
> [their own apps](https://radioparadise.com).

<p>
  <img src="docs/images/player.png" width="240" alt="The player: a photo in a frame on a blurred copy of itself">
  <img src="docs/images/channels.png" width="240" alt="The channel list">
  <img src="docs/images/quality.png" width="240" alt="The menu with sound quality settings">
</p>

<img src="docs/images/tablet.png" width="736" alt="On a tablet, with the coming songs in view">

## What it does

**Sound**

- Lossless FLAC, or 320k, 128k and 64k AAC
- Auto quality by default: 320k on Wi-Fi, 128k on mobile data, 64k when roaming or with Android's Data Saver
- A switch to not play while roaming
- Bit-perfect output to USB DACs on Android 14 and later: the station's samples, untouched
- No gaps between songs

**Listening**

- Every Radio Paradise channel, joined live, with how many people are listening
- Skip and go back, and see the songs coming up
- Skips start fast, because the first seconds of the next three songs are already loaded
- Picks up where you were after the network drops
- Sleep timer, by minutes or at the end of the song
- Plays in the background, with lock screen and headset controls, and a heart to like the song from there

**Every song**

- Lyrics, artist info, and the station's photo slideshow
- How listeners voted, from 1 to 10, and what they wrote about the song
- Likes, kept on the phone or saved to your Radio Paradise account
- Share a song, or open it in Spotify, TIDAL, Qobuz, Apple Music or any installed app that takes Android's
  standard music search

**Every screen**

- One calm look, where the only colour is the photo on show
- Layouts for phones, tablets and foldables, also half open like a laptop or a book
- Works with text at double size

No ads and no analytics. See [Privacy](#privacy) for what is sent where.

**Not included:** rating songs from 1 to 10, writing or voting on comments, offline downloads, Chromecast, and
Radio 2050 episodes (its live stream works). Android Auto browsing is built in but has not been tested in a car.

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

Full text: [privacy policy](docs/privacy-policy.md).

"Open in" hands the song's title, artist and album to the app you pick, and nothing before you do.

## How it works

- [docs/architecture.md](docs/architecture.md): where things are in the code
- [docs/station-api.md](docs/station-api.md): the station API as the app uses it
- [docs/releasing.md](docs/releasing.md): signing and releases

Contributions are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Third-party parts

- **Icons:** [Untitled UI](https://www.untitledui.com/license). Free to use in apps, but the files can't be
  redistributed, so `tool/fetch_icons.dart` downloads them instead of keeping them here.
- **Fonts:** Figtree, SIL Open Font License, in `assets/licences`.
- **Music, covers, photos and song info** belong to Radio Paradise and their owners. They are loaded while the
  app runs. The only ones in this repository are those visible in the screenshots. "Radio Paradise" is the station's name, used here only to say
  what the app plays.

## Licence

[GPL-3.0](LICENSE). You can use, change and share this app, as long as you share the source of your version under
the same licence. It covers the code here, not the third-party parts above.
