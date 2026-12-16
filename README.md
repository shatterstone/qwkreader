# QwkReader

[![Latest release](https://img.shields.io/github/v/release/shatterstone/qwkreader)](https://github.com/shatterstone/qwkreader/releases/latest)
[![License: GPL-3.0](https://img.shields.io/github/license/shatterstone/qwkreader)](LICENSE)
![Platforms: Windows | Linux](https://img.shields.io/badge/platform-Windows%20%7C%20Linux-blue)

A graphical offline mail reader for BBS **QWK** packets, in the tradition of Blue Wave, SLMR and
MultiMail. Written in Free Pascal with Lazarus; runs on Windows and Linux.

![QwkReader icon](app/icon/qwkreader-256.png)

## Features

- Reads QWK and **QWKE** packets (Synchronet, Mystic, Renegade, PCBoard-style doors), including long
  To/From/Subject lines, Synchronet `HEADERS.DAT` and `TOREADER.EXT`.
- Messages shown on a true 80-column **CP437 character grid** with ANSI, Synchronet Ctrl-A, Mystic/Renegade
  pipe and PCBoard `@X` color codes. Block and shade characters are drawn solid, so ANSI art looks right.
- Plain messages **word-wrap** and follow the theme; ANSI art and tables are detected and left unwrapped.
- **Threaded** message lists (by reply number or Message-ID), with unread tracking per BBS.
- **Saved messages:** every packet is kept in a per-BBS SQLite file, so history carries over from packet to
  packet, and each message records the packet it came from.
- **Replies:** quoting in the classic ` XX> ` style, a reply queue, and `.REP` export to upload to the BBS.
- **Taglines:** grab them from messages, collect them in bulk, and add a random one to replies.
- **Bulletins & Files:** welcome and news screens, bulletins and new-file lists from the packet.
- Light, dark, or follow-the-system **themes**.
- Recovers what it can from damaged ZIP packets.

## Download and run

Download the archive for your system from the Releases page. Each archive has a `.sha256` file next to it
for checking the download: `Get-FileHash <file>` in PowerShell, or `sha256sum -c <file>.sha256` on Linux.

**Windows (10 or 11, 64-bit):** unzip `qwkreader-<version>-win64.zip` anywhere and run `qwkreader.exe`.
It is a single file with nothing to install.

**Linux (x86-64):** extract `qwkreader-<version>-linux-x86_64.tar.gz` and run `./qwkreader`, or run
`./install.sh` to add it to your applications menu and have `.qwk` files open in it (installs under
`~/.local`, no root needed). It needs GTK 2 (`libgtk2.0-0`), which any normal desktop install has. SQLite
(`libsqlite3-0`) is used for message history if present.

Settings, read flags, queued replies, taglines and saved messages live in `%APPDATA%\QwkReader` on Windows
and `~/.config/QwkReader/` on Linux. **Portable mode:** put a `settings.ini` (even an empty one) next to the
program and QwkReader keeps everything in that folder instead, e.g. on a USB stick. `QWKREADER_HOME`, if set,
overrides both.

## Using it

- **Ctrl+O** opens a packet (`.qwk`, `.qw1`, ... or `.zip`). For ARJ/LZH packets, extract them first and
  use **File > Open Extracted Folder**.
- **Ctrl+S** opens a BBS's saved messages without a packet.
- **Space** pages through a message, then moves to the next unread one. **N** next unread, **R** reply,
  **E** new message, **U** mark unread, **M** toggle mark, **T** grab tagline, **Ctrl+C** copy message.
- **Ctrl+R** marks every message in the current conference read; **Ctrl+Shift+R** marks all conferences read.
  Both are also on the conference list's right-click menu.
- Replies collect in the **Reply Queue**; **Ctrl+E** writes `BBSID.REP` to upload to the BBS.
- **View** menu: threaded or flat lists, colors, kludge lines, empty conferences, and **Theme**.
- Plain messages wrap to the window and follow the light or dark theme. Messages with ANSI art or drawn
  tables are detected and shown unwrapped at 80 columns; art always stays on black. **View > Word Wrap**
  (Automatic / On / Off) and **View > Message Pane** (Follow Theme / Always Black) override this.
- Drag the dividers between column headings to resize columns.

### Saved messages

Each BBS gets one SQLite file (`messages/BBSID.db`). It is a cache: if it is missing it is recreated the
next time you open a packet from that BBS; if it is damaged, QwkReader offers to move it aside and start
fresh, or carries on without history. Deleting it only loses history from older packets. Read flags,
replies and taglines are kept in separate files.

## Building

See **[docs/BUILDING.md](docs/BUILDING.md)** for prerequisites and step-by-step instructions for Windows
and Linux. In short, with [Lazarus](https://www.lazarus-ide.org/) installed:

```sh
lazbuild app/qwkreader.lpi        # the reader   -> app/bin/qwkreader(.exe)
./build-dump.sh                   # qwkdump CLI  -> qwkdump/bin/qwkdump   (build-dump.ps1 on Windows)
./release.sh                      # release tarball in dist/              (release.ps1 on Windows)
```

## Source layout

| Folder | What it is |
|---|---|
| `core/` | Packet library, no UI: ZIP reading with damaged-archive recovery (`qwkarchive`), CONTROL.DAT / DOOR.ID / TOREADER.EXT / HEADERS.DAT (`qwkcontrol`), MESSAGES.DAT (`qwkmessages`, `qwkpacket`), CP437 (`qwkcp437`), body and kludge parsing (`qwktext`), color codes to a character grid (`qwkcolors`), threading (`qwkthreads`), quoting and `.REP` writing (`qwkreplies`), taglines, read flags and reply queue (`qwkstorage`), the SQLite message base (`qwkbase`) |
| `app/` | Lazarus GUI. Forms are built in code rather than `.lfm` files. `ansiview` is the message grid, `apptheme` the light/dark themes, `headerbar` the column headings |
| `qwkdump/` | Command-line tool for inspecting and testing packets (`--list`, `--thread`, `--show`, `--check`, `--taglines`, `--rep-test`, `--import`, `--art`) |
| `packaging/` | Files that go into the release archives: user README, Linux `install.sh`, desktop entry, MIME type |
| `docs/` | Build and install notes |

## To do

- [ ] Test the message base with a second packet from the same BBS (so far tested by re-opening one packet).
- [ ] Test the Taglines menu and **Export Replies** in the GUI, then upload a real `.REP` to a BBS.
- [ ] macOS build.
- [ ] Blue Wave packets; ARJ/LZH/RAR packets without extracting first; conference add/drop requests; search.
- [ ] Column sorting; a settings window for fonts and colors.

## License

QwkReader is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License, version 3 or (at your option) any later version**. If you distribute a modified
version, or a program built on this code, it must be released under the GPL too, with its source. See
[LICENSE](LICENSE). QwkReader comes with ABSOLUTELY NO WARRANTY.

## Commit signing

Commits and tags in this repository are signed with an SSH key and show as **Verified** on GitHub.

## History

QwkReader began as a C#/Avalonia app and was ported to Free Pascal. The last commit with the C# version is
tagged `csharp-version`.
