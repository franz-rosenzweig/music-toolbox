# Music Toolbox

A native Mac app for one job: getting music from a Mac into a self-hosted library, and from the
library onto players. Not a music player.

- **Needs You**: what waits on a decision: imports (MusicBrainz candidates and search, accept, import
  as-is, English names), names not in Latin letters, covers, and the library health fixes. When the
  server has a CD drive that rips by itself (the panel's `GET /api/cd`), a card at the top shows the CD,
  a segment per track and where it ended up, and a line in the sidebar follows it while it rips.
- **Find**: the panel's Find (`/api/find`): music to look for on Soulseek or YouTube Music, or a whole
  YouTube playlist. Soulseek lists the best folders with format, track count, size and queue; YouTube
  songs and playlist songs download only after you tick that you own the recordings. A playlist's
  downloaded songs can go in as one album, which also writes its playlist file.
- **Upload**: folders and files, by drag and drop or the Add menu. Chunked and resumable (the panel's
  `/upload` protocol, with a checksum per file); pausing, a dropped connection or quitting the app all
  carry on where they stopped.
- **Rip**: an audio CD in the drive is recognised through MusicBrainz (disc ID from its table of contents),
  titles, artist, year and cover filled in (editable; a menu picks between releases). Each track is copied
  off the disc, encoded to FLAC with `flac --verify`, tagged with MusicBrainz IDs and the cover, and saved in
  `~/Music/CD Rips/Artist/Album/` (Settings changes the folder); "Rip and Upload" then sends it through the
  upload, where the panel's beets matches it. Needs `flac` (`brew install flac`). A set of discs shares one
  folder and carries DISCNUMBER/DISCTOTAL tags; the screen shows "Disc 2 of 2" and which discs are already in
  the folder, and keeps "Rip" as the main button until the set is complete, so one upload sends all of it.
  The disc is ejected when the rip is done (a switch next to the buttons).
  "Find…" (on the Rip screen and in an import) searches MusicBrainz by whatever is printed on the
  release: artist, album, year, country, label, catalog number, barcode, discs, tracks, format, or its link,
  and shows each edition's discs, barcode and catalog number. When a set's other discs are tagged as a
  different release, "Retag Them" gives them the chosen release's tags.
- **When Connected** (Settings): the app comes to the front on the Rip screen when an audio CD goes in, and on
  the device page when a player is connected; each is a switch, and "Open at Login" starts the app at login so
  it is there to be shown. With either switch on, closing the window leaves the app running.
- **Library**: search, filters and sort, the lyrics coverage, an album's covers and lyrics (read, paste,
  remove, instrumental, look up), send it to a device, and play a track to see what it is.
- **History** and **Activity**: every change with an undo that says what it would do first, and the
  jobs the panel ran with their logs.
- **Devices**: a player is any volume with a `.dap-sync-target` marker (the file the `dap-sync-mac.sh`
  script writes, so both agree). The device's queue is copied to it with rsync over ssh; Everything,
  Mirror (with the list of what it would remove, behind a confirmation) and Check are in the More menu.
  The device page also lists what it cannot play (Fix has the panel repair it in place), the albums
  added since the last copy, the library albums not on the device (missing, partly there, or an older
  version, each with Queue), and the copy history. The panel can't see the device, so the app sends it
  the device's file list when the device is connected and after every copy. A copy that fails or is
  cancelled says in the copy history where it stopped, when the bytes last moved and what rsync said,
  and keeps rsync's whole log (every file with its time) in `~/Library/Logs/Music Toolbox`.
- **UI is labels only**: counts, names and controls. No hint lines, taglines or captions.

All of it goes through the panel's JSON API, so it does what the web page does ([docs/PARITY.md](docs/PARITY.md)).

## Build

Needs macOS 26, Xcode, and Homebrew's rsync 3.1+ (`brew install rsync`; Apple's has no `--info`).

```sh
./build.sh && open "build/Music Toolbox.app"
```

Signed with an Apple Development identity if the keychain has one, ad hoc otherwise (`MUSIC_SIGN` picks).

## First run

Settings asks for the panel's address, user and password (kept in the Keychain), and for the ssh
address and music folder of the server that holds the library (rsync's road). Nothing about a server is
built into the app.

The ssh key has to get in without a prompt. If the server uses Tailscale SSH in check mode, ssh just
waits for you to sign in at a link Tailscale prints. The app catches that link and puts a Tailscale
Sign-In bar with an Open button above the page. Reading the queue never goes over ssh, so the page
loads either way, and a copy carries on as soon as you've signed in.

## Test

```sh
RIP_REAL=1 ./selftest.sh WORK --rip   # a real rip of the disc in the drive into WORK/rips, then on to the stand-in
PANEL_SAMPLES=FILE ./selftest.sh      # also replay the panel's recorded answers for History, lyrics, covers, health
./selftest.sh [WORK]                  # stand-in panel, pretend server, an exFAT disk image as the player
./selftest.sh WORK --real user@host   # instead: one small album from the real library, read-only there
```

The app drives its own upload and copy code; the script then compares files byte for byte. Pictures
land in `WORK/out`. The window is on screen for about a minute and a disk called MTTESTDAP comes and goes.

The server API the app uses is in [docs/server-api.md](docs/server-api.md).
