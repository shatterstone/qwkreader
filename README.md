# QwkReader

A graphical offline mail reader for BBS QWK packets, in the tradition of Blue Wave, SLMR and
MultiMail.

There are two implementations while the port finishes:

- **`pascal/`: Free Pascal + Lazarus (the future of the project).** Native on Windows, Linux and macOS.
- `src/`: the original C# / .NET 8 / Avalonia version.

## Pascal version

Prerequisites and step-by-step build instructions for Windows and Linux: [docs/BUILDING.md](docs/BUILDING.md).

Lazarus 4.8 / FPC 3.2.2 are installed in `D:\lazarus`.

```powershell
D:\lazarus\lazbuild.exe pascal\app\qwkreader.lpi      # GUI  -> pascal\app\bin\qwkreader.exe
.\pascal\build-dump.ps1                               # CLI  -> pascal\qwkdump\bin\qwkdump.exe
```

`qwkreader.exe` is a single ~2 MB file with no runtime to install. The project opens in the
Lazarus IDE too (`pascal\app\qwkreader.lpi`); the forms are built in code rather than `.lfm` files.

| Folder | What it is |
|---|---|
| `pascal/core` | Packet library: ZIP reading with damaged-archive recovery (`qwkarchive`), CONTROL.DAT / DOOR.ID / TOREADER.EXT / HEADERS.DAT (`qwkcontrol`), MESSAGES.DAT (`qwkmessages`, `qwkpacket`), CP437 (`qwkcp437`), body/kludge parsing (`qwktext`), color codes to a character grid (`qwkcolors`), threading, quoting and REP writing (`qwkreplies`), taglines, read-state and reply-queue storage |
| `pascal/app` | Lazarus GUI. `ansiview` draws messages as a true 80-column CP437 grid; block and shade characters are painted solid so ANSI art has no gaps. If a Px437 IBM VGA font (from the Ultimate Oldschool PC Font Pack) is installed, it is used automatically |
| `pascal/qwkdump` | Command-line test tool, same options as the C# one, plus `--import <dir>` to test the message base |

Settings (`settings.ini`), read flags, queued replies (one text file each) and `taglines.txt` live in
`%APPDATA%\QwkReader` (override with `QWKREADER_HOME`). The taglines file is shared with the C# version.

### Saved messages (message base)

Every packet you open is saved into `messages\BBSID.db`, one SQLite file per BBS, and the reader shows the
whole history, not just the current packet. **File > Open Saved Messages** (Ctrl+S) reads a BBS's history
with no packet at all; replies still work. Each message records the packet it arrived in (file name and the
packet date from CONTROL.DAT), shown under the subject; the `packets` table logs every import.

The message base is only a cache:

- **Missing file:** it is created the next time a packet for that BBS is opened.
- **Damaged file:** the reader offers to move it aside (`.damaged-<date>`) and start a new one; say no and it
  just shows the packet without history. It never stops the program.
- **No SQLite library:** history is switched off and noted in the status bar. Windows uses the built-in
  `winsqlite3.dll` (or a `sqlite3.dll` placed next to the exe); Linux and macOS use the system SQLite.
- **Deleting it is always safe:** read flags, queued replies and taglines live in other files, so only the
  history from older packets is lost. Re-opening old packet files rebuilds it.

Bodies are zlib-compressed: Mystic's 58 MB of message text takes 27 MB. Schema (version 1):
`messages` (headers, `packet_id`, compressed `body`; unique on conference + number + date + sender),
`packets` (`file_name`, `packet_date`, `imported_at`, counts), `conferences`, `meta` (BBS name, user, door,
QWKE support).
Keys are the same as below, plus **Space** to page through a message and then jump to the next unread one,
and **Ctrl+C** to copy the message text.

**Bulletins & Files** (top of the conference list) shows the packet's welcome and news screens, bulletins and the
new-files list. The window title always shows the conference you are reading.

**View > Theme**: Use System Setting (default; follows Windows' light/dark app setting, live), Light or
Dark. On Windows, dark covers the title bar, menus, lists, scrollbars, buttons and the reply editor
(`apptheme.pas`); standard message boxes and file dialogs stay Windows-standard. The column headings are
drawn by QwkReader (`headerbar.pas`) so they follow the theme; drag a divider to resize a column (widths are
saved in `settings.ini`).

### To do

- [ ] **Test the message base with a second packet from the same BBS.** Only one packet per BBS was
      available, so far tested by re-opening the same packet. Check that only new messages are added, older
      ones stay with the first packet as their source, and the `packets` table has two rows
      (`qwkdump <packet> --import <dir>` reports all of this).
- [ ] Test in the GUI: Taglines menu (grab / collect / auto-add) and File > Export Replies (.REP); then
      upload a real .REP to a BBS.
- [x] Build and try on Linux (Linux Mint 22.1, GTK 2): done, see docs/BUILDING.md.
- [ ] Build and try on macOS.
- [ ] Blue Wave packets; ARJ/LZH packets without extracting first; conference add/drop requests; search.
- [ ] Decide when to retire the C# version (`src/`) and merge `pascal-port`.

## C# version

## Build and run

The .NET 8 SDK lives in `D:\dotnet` (not on PATH). `dn.ps1` runs it with all NuGet caches on D:.

```powershell
.\dn.ps1 build
.\dn.ps1 run --project src\QwkReader.App -- E:\multimail\ttbmail.qwk
.\dn.ps1 run --project src\QwkReader.Cli -- E:\multimail\MYSTIC.qwk --thread 16
```

The finished Windows app (no .NET install needed) goes to `publish\win-x64\QwkReader.exe`;
keep the three DLLs next to it:

```powershell
.\dn.ps1 publish src\QwkReader.App -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o publish\win-x64
```

Self-contained builds for other platforms:

```powershell
.\dn.ps1 publish src\QwkReader.App -c Release -r linux-x64 --self-contained -o publish\linux-x64
.\dn.ps1 publish src\QwkReader.App -c Release -r osx-arm64 --self-contained -o publish\osx-arm64
```

## Layout

| Project | What it is |
|---|---|
| `src/QwkReader.Core` | Packet format library, no UI: ZIP reading (with recovery for damaged archives), CONTROL.DAT / DOOR.ID / TOREADER.EXT / HEADERS.DAT, MESSAGES.DAT, CP437, color codes (ANSI, Synchronet Ctrl-A, pipe, PCBoard @X), kludges, threading, quoting, .REP writing, read-state and reply-queue storage |
| `src/QwkReader.App` | Avalonia GUI: conferences / message list / message view, reply editor |
| `src/QwkReader.Cli` | `qwkdump`, a test tool for inspecting packets from the command line |

## Using it

- **Ctrl+O** open a packet (or File → Open Extracted Folder for ARJ/LZH packets you unpacked yourself)
- **N** next unread · **R** reply · **E** new message · **U** mark unread · **M** toggle mark
- Replies go to the *Reply Queue* conference; **Ctrl+E** writes `BBSID.REP` to upload to the BBS
- View menu: threaded or flat list, colors on/off, show kludge lines, show empty conferences
- **Taglines** menu: **T** grabs the tagline from the current message (you can edit it first);
  *Collect All* harvests every tagline in the packet; optionally collect automatically on open
  and add a random tagline to each new reply. Duplicates are skipped. The file is plain text, one per line
  (`taglines.txt` in the settings folder unless you choose another, e.g. `E:\multimail\taglines`)
- Read flags, queued replies, taglines and settings live in `%APPDATA%\QwkReader` (override with `QWKREADER_HOME`)

## Not done yet

- Blue Wave (.MIX/.FTI/.INF/.DAT) and OMEN/SOUP formats
- ARJ/LZH/RAR packets directly (needs external unpackers)
- Conference add/drop requests, search, keeping messages across packets (a local message base)
- Font and colour preferences, a settings window
