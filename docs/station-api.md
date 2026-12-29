# Station API, as used here

This API is undocumented and can change at any time. Checked live in December 2026. Please be gentle with it:
the station pays for the bandwidth.

| Call | Use |
| --- | --- |
| `GET api.radioparadise.com/api/list_chan?ver=3` | Channels, art, listener counts |
| `GET /api/gapless?chan&bitrate&lengthMinutes&player_id` | About 15 upcoming songs, one audio file each, with the live position |
| same, `&event=<last event_id>` | The songs after that one |
| same, `&action=sync_chan_<chan>` | Ignore any saved position, start live |
| `GET /api/now_playing?chan` | Current song only |
| `GET /siteapi.php?file=music::song&song_id&withWiki=true` | Lyrics, votes, artist text |
| `GET /siteapi.php?file=comments::list&song_id&comments_num&order&comments_offset` with cookies | Listener comments. `order`: `most_popular`, `least_popular`, `newest`, `oldest` |
| `POST /api/auth` with `username`, `passwd` | Signs in. Sets the cookies `C_user_id`, `C_username`, `C_passwd`, `C_validated` |
| `GET /api/auth` with those cookies | Extends the session. Without cookies it gives an anonymous visitor's, which is enough to read comments |
| `GET /api/rating?song_id&rating` with those cookies | Rates a song, 1 to 10 |
| `GET /siteapi.php?file=account::profile-favorites&profile_user_id&mode=High&lower_limit&upper_limit&list_limit&list_offset` | Songs rated within limits |
| `https://stream.radioparadise.com/<name>-<128\|320\|flac>` | Plain live streams (main mix: `aac-128`, `aac-320`, `flac`) |

- `bitrate`: 0 = 32k, 1 = 64k, 2 = 128k, 3 = 320k AAC, 4 = FLAC. FLAC is 44.1 kHz, 16-bit stereo on every channel.
- `player_id` is a random ID the app makes on first start.
- Songs of type `P` are short station announcements. `isPlayableAfterSkip: false` means a skip must not land on them.
- A song list is good for 45 minutes (`timeout_millis`).
- Radio 2050 returns no song list, so the app uses its live stream.
- Without a valid session, account calls answer the plain text `auth failure` with status 200
  (`cookie auth failure` for comments).
- There is no "favourite" besides ratings. The station's own channel of a listener's songs, My Paradise, opens
  after 100 ratings.
- Not confirmed: that a rating of 0 clears a rating.
- The app does not call `update_history`, which reports plays for signed-in listeners.
