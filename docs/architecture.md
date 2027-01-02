# Architecture

A Flutter app with one screen, a few sheets, and one object that owns playback.

| File | What it does |
| --- | --- |
| `lib/main.dart` | Starts the audio service and hands `Scope` (player, settings, API, account) to the widgets |
| `lib/player.dart` | `RadioHandler`: queue, live position, skipping, reconnecting, sleep timer, media session |
| `lib/api.dart` | Calls to the station |
| `lib/song_server.dart` | Holds the first seconds of the next songs, see below |
| `lib/account.dart` | Sign-in, and likes to and from the station |
| `lib/song_links.dart` | Sharing, and opening songs in other music apps. The Android side is `MainActivity.kt` |
| `lib/comments.dart` | Listener comments, and turning their HTML into plain blocks of text and quotes |
| `lib/models.dart` | Channels, songs, playlists, sound qualities |
| `lib/store.dart` | Settings and liked songs, in shared preferences |
| `lib/ui/` | Player screen, sheets, artwork, theme |
| `lib/brand.dart` | App name and links |
| `packages/bit_perfect/` | Local Android plugin for untouched USB output |
| `packages/network_cost/` | Local Android plugin that reports metered, roaming and Data Saver |

## Playback

The station serves each song as its own file, plus the position that is live now. `RadioHandler` loads about 15
songs into [just_audio](https://pub.dev/packages/just_audio), seeks to the live position, and fetches more
before the queue runs out. That gives gapless play and skipping.

- A song list goes stale after 45 minutes. Pressing play after that joins live again.
- After an error it retries with growing pauses. The first three tries keep your song and position, later ones
  go back to live. After six it stops and says so.
- Every load has a generation number. When a newer one starts, older ones notice and stop.
- Channels without a song list (Radio 2050) use the plain live stream, without skipping.
- The player reports many times a second. `_broadcast` only passes real changes to Android, or the lock screen
  falls behind.

### Quality and mobile data

`qualityFor` in `player.dart` decides the quality from the listener's choice and the connection. Data Saver wins
over the choice, because Android has its own switch to exempt an app.

- When the connection changes, the current song ends as it began and the songs after it are replaced in the
  player, so nothing is heard. A change down to 64k (Data Saver, roaming on Auto) reloads the same song at once.
- "Don't play while roaming" stops the player instead of pausing it, because a paused player keeps downloading.
  The notification stays, and playing again is up to the listener.
- Data Saver and roaming also keep the photos off. They use more data than 64k music.

### Fast skipping

`SongServer` is a small HTTP server on 127.0.0.1 that sits between the player and the station. Once the current
song plays, it fetches the first seconds of the next three songs into memory. On a skip the player gets those at
once, while the rest comes from the station.

- `SongServerIsolate` runs it on its own thread, so a busy screen can't slow the music down.
- Addresses contain a random key, so other apps can't use it.
- If it can't start, the player gets the station's own addresses.
- `network_security_config.xml` allows unencrypted traffic to 127.0.0.1 only.
- The screen moves to the new song on the tap, before the player gets there.

## Account

The heart in the media controls is a custom action of the media session. Android 13 and later show it in the
notification; on older versions `audio_service` only passes it to cars and watches.

Likes always change on the phone first. When signed in, `Account` turns them into ratings and queues them in
`Store.unsentRatings`, so they survive being offline or an ended session. Unliking restores the rating from
before, or sends 0 when there was none. Unliked songs are remembered, so they don't return with the next sync.

## Open in

The app asks Android which apps handle `MEDIA_PLAY_FROM_SEARCH`, the standard request to look up and play a song
by name. There is no list of apps to maintain. The ones opened most come first, counted on the
phone.

## Android Auto

Android Auto draws the screen itself. It asks `RadioHandler` for the channels (`getChildren`), starts one
(`playFromMediaId`), and passes voice requests on (`playFromSearch`).

- It can do so when the app is not open. Requests then wait until the channels from last time are loaded.
- It does not load web addresses in a list, so `ChannelArtProvider` downloads the channel pictures and keeps them for
  a week. Other apps can ask it too, so it only serves the station's channel pictures.
- `channelNamed` in `models.dart` finds the channel in a voice request.
- Android Auto hides apps that don't come from Google Play. To try a build of your own, turn on "Unknown sources" in
  the developer settings of Android Auto.

## Layouts

`_Player` in `player_screen.dart` picks one of four shapes from the window size and the fold:

| Shape | When | Layout |
| --- | --- | --- |
| `phone` | Narrower than 600 | Picture on top, controls below. The picture takes the height that is left |
| `side` | Landscape, or nearly square like an unfolded phone | Picture left, controls right, queue below them if tall enough |
| `tall` | Upright tablet | Picture on top, controls and queue below |
| `tabletop` | Folded half open like a laptop | Picture above the fold, controls below |

A foldable held half open like a book uses `side`, split exactly at the fold. `test/layout_test.dart` draws them
all, at normal and double text size.

## Look

The screens are neutral: white on near-black, one font. Colour comes from the pictures.

- `Slides` runs the slideshow and passes the current picture on, so the frame and the background always match.
- `Ambient` fills the screen with a blurred, darkened copy. It blurs a 48 pixel copy once per picture. A live blur
  would run again for every frame, because the progress bar keeps moving.
- Margins and corners are `edge` and `corner` in `theme.dart`.

## Bit-perfect output

`BitPerfectPlugin.kt` uses `AudioManager.setPreferredMixerAttributes` with `MIXER_BEHAVIOR_BIT_PERFECT`, for
USB devices that offer 44.1 kHz, 16-bit stereo. Android 14 or later.

- It is a plugin, not part of the activity, so it works when a headset or car starts playback with no screen.
- The audio attributes must match the player's, and it needs the `MODIFY_AUDIO_SETTINGS` permission.
- It is only requested for lossless, and dropped on stop so other apps get the DAC back.
- When the mode changes during a song, the player seeks to where it is, so Android opens the output again.

To check on a phone while playing:

```sh
adb logcat -s BitPerfect
adb shell dumpsys media.audio_flinger | grep -i bitperfect -A 2
```

The active track should say `true` in the `BitPerfect` column.

## Tests

`test/player_test.dart` runs the real `RadioHandler` against a fake audio platform, USB output and station.
The files in `test/fixtures` have the shape of real API answers with made-up songs.
