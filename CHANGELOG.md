# Changelog

What changed in each QwkReader release. The newest release is at the top. Changes waiting for the next release
go under **Unreleased**, so the release notes are ready when it ships.

## Unreleased

- **Mark Conference Read** (Ctrl+R) and **Mark All Conferences Read** (Ctrl+Shift+R), on the Message menu
  and the conference list's right-click menu.
- Added this changelog.

## [0.2.2] - 2026-11-28

### Added

- **Word wrap.** Plain messages wrap to the window. Messages with ANSI art or drawn tables are detected and shown
  unwrapped at 80 columns.
- **Light message pane.** With the light theme the reading pane is white, with a darker palette so colored
  text stays readable. ANSI art always stays on black.
- **View > Word Wrap** (Automatic / On / Off) and **View > Message Pane** (Follow Theme / Always Black).
- `qwkdump --art` reports how a packet's messages are classified (text / table / art).
- README badges for the latest release, license and platforms.

## [0.2.1] - 2026-11-28

Packaging only; no changes to the reader itself.

### Added

- `FILE_ID.DIZ` in both archives, for BBS file areas.
- A `.sha256` file is published next to each archive.

### Changed

- The Windows zip is flat: `FILE_ID.DIZ`, `README.txt`, `qwkreader.exe`, `qwkdump.exe` and `LICENSE.txt` sit at
  the top level.

## [0.2.0] - 2026-11-28

First public release.

- Reads QWK and QWKE packets (Synchronet, Mystic, Renegade and others), including long To/From/Subject lines,
  `HEADERS.DAT` and `TOREADER.EXT`.
- Messages shown on an 80-column CP437 character grid with ANSI, Synchronet Ctrl-A, Mystic/Renegade pipe and
  PCBoard `@X` colors.
- Threaded message lists and unread tracking for each BBS.
- Saved messages: every packet is kept in a SQLite file for each BBS, so history carries over between packets.
- Replies with ` XX> ` quoting, a reply queue and `.REP` export.
- Taglines: grab, collect and add random taglines to replies.
- Bulletins, welcome/news screens and new-file lists.
- Light, dark or system theme. Resizable columns.
- Portable mode (`settings.ini` next to the program).
- Recovers what it can from damaged ZIP packets.

[0.2.2]: https://github.com/shatterstone/qwkreader/releases/tag/v0.2.2
[0.2.1]: https://github.com/shatterstone/qwkreader/releases/tag/v0.2.1
[0.2.0]: https://github.com/shatterstone/qwkreader/releases/tag/v0.2.0
