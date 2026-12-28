# Architecture

A Flutter app with one screen, a few sheets, and one object that owns playback.

| File | What it does |
| --- | --- |
| `lib/main.dart` | Starts the audio service and hands `Scope` (player, settings, API) to the widgets |
| `lib/player.dart` | `RadioHandler`: queue, live position, skipping, reconnecting, sleep timer, media session |
| `lib/api.dart` | Calls to the station |
| `lib/models.dart` | Channels, songs, playlists, sound qualities |
| `lib/store.dart` | Settings and liked songs, in shared preferences |
| `lib/ui/` | Player screen, sheets, artwork, theme |
| `lib/brand.dart` | App name and links |
| `packages/bit_perfect/` | Local Android plugin for untouched USB output |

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

## Layouts

`_Player` in `player_screen.dart` picks one of four shapes from the window size and the fold:

| Shape | When | Layout |
| --- | --- | --- |
| `phone` | Narrower than 600 | Controls over the lower part of the picture |
| `side` | Landscape, or nearly square like an unfolded phone | Picture left, controls right, queue below them if tall enough |
| `tall` | Upright tablet | Picture on top, controls and queue below |
| `tabletop` | Folded half open like a laptop | Picture above the fold, controls below |

A foldable held half open like a book uses `side`, split exactly at the fold. `test/layout_test.dart` draws them
all, at normal and double text size.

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
