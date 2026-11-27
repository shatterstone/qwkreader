# Building and installing QwkReader

Working notes on prerequisites, kept up to date as the project is built and tested on each
platform. The GitHub README's install and build sections will be written from this.

QwkReader (the Pascal version in `pascal/`) has two programs:

| Program | What it is |
|---|---|
| `qwkreader` / `qwkreader.exe` | the reader (Lazarus GUI) |
| `qwkdump` / `qwkdump.exe` | command-line tool for inspecting packets and testing |

---

## Running QwkReader (end users)

### Windows

- **Supported:** Windows 10 or 11, 64-bit. (Dark mode needs Windows 10 1903 or later.)
- **Install:** copy `qwkreader.exe` anywhere and run it. It is a single file; nothing else to install.
- **SQLite** (saved messages / history): uses Windows' built-in `winsqlite3.dll`. A `sqlite3.dll`
  placed next to the exe is used instead if present. Without either, the reader still works,
  just without history.
- **Data folder:** `%APPDATA%\QwkReader` (settings, read flags, reply queue, taglines, saved messages).
  Set `QWKREADER_HOME` to use another folder.
- **Optional:** a Px437 IBM VGA font from the *Ultimate Oldschool PC Font Pack* for an authentic
  message view; picked up automatically if installed.

### Linux

Tested on **Linux Mint 22.1** (Ubuntu 24.04 base), x86-64.

- **Runtime libraries** (present on any normal desktop install):
  - GTK 2: `libgtk2.0-0` (the LCL's default widgetset)
  - SQLite 3: `libsqlite3-0` (optional; without it there is no message history)
  - X11 (or XWayland)
- **Install:** copy the `qwkreader` binary somewhere on your `PATH` (e.g. `~/.local/bin`) and run it.
- **Data folder:** `~/.config/QwkReader/` (or `QWKREADER_HOME`).
- **Fonts:** uses DejaVu Sans Mono / Liberation Mono for the message view; a Px437 VGA font is
  used if installed.
- **Themes:** *System* follows the desktop's GTK theme. *Dark* recolors QwkReader's own lists and
  panels; menus and scrollbars stay with the GTK theme.

---

## Building from source

Both programs are built from the same source on every platform. Compiler: **Free Pascal 3.2.2**.
IDE / build tool: **Lazarus** (`lazbuild`) for the GUI.

### Windows

1. **Install Lazarus 4.8** (includes Free Pascal 3.2.2), 64-bit:
   - Download `lazarus-4.8-fpc-3.2.2-win64.exe` from <https://www.lazarus-ide.org/> (SourceForge),
     or `winget install Lazarus.Lazarus`.
   - To install for your user only (no admin prompt) and to a drive of your choice, run the
     installer as:
     ```powershell
     .\lazarus-4.8-fpc-3.2.2-win64.exe /CURRENTUSER /DIR="D:\lazarus"
     ```
   - About 1.3 GB installed.
2. **Build the reader:**
   ```powershell
   D:\lazarus\lazbuild.exe pascal\app\qwkreader.lpi
   ```
   Output: `pascal\app\bin\qwkreader.exe` (about 2 MB).
3. **Build qwkdump** (optional):
   ```powershell
   .\pascal\build-dump.ps1
   ```
   Output: `pascal\qwkdump\bin\qwkdump.exe`. The script expects FPC at
   `D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe`; edit the path if Lazarus is elsewhere.

Nothing else is needed: no C compiler, no extra libraries.

### Linux (Debian, Ubuntu, Linux Mint)

1. **Install Lazarus and Free Pascal** from the distribution's packages:
   ```sh
   sudo apt install lazarus
   ```
   This pulls in `fpc` 3.2.2, `lcl-gtk2` and the GTK 2 development files. On Mint 22.1 / Ubuntu
   24.04 that is Lazarus 3.0, which builds QwkReader without changes.
2. **Build the reader:**
   ```sh
   lazbuild pascal/app/qwkreader.lpi
   ```
   Output: `pascal/app/bin/qwkreader` (about 3.6 MB). The first build also compiles the LCL, so
   it takes a minute; later builds take seconds.
3. **Build qwkdump** (optional):
   ```sh
   ./pascal/build-dump.sh
   ```
   Output: `pascal/qwkdump/bin/qwkdump`.

**For testing without a display** (e.g. on a server over SSH) these were also installed:
`xvfb` (virtual X display), `xdotool` (clicking), `imagemagick` (screenshots). They are not needed
to build or run QwkReader on a desktop.

### Not yet tried

- **macOS** (Lazarus with the Cocoa widgetset). Expected to build with `lazbuild --ws=cocoa`;
  untested.
- **Other Linux widgetsets** (Qt5/Qt6 via `lazbuild --ws=qt5`); untested.
- **Static SQLite** (one self-contained binary that never needs the system SQLite): possible, needs a
  C compiler to build `sqlite3.o` per platform; not set up.

---

## Tested configurations

| Date | Platform | Toolchain | Result |
|---|---|---|---|
| 2026-11-27 | Windows 11 (10.0.26300), x64 | Lazarus 4.8, FPC 3.2.2 | GUI + qwkdump build and run; light/dark/system themes |
| 2026-11-27 | Linux Mint 22.1, x86-64, GTK 2 | Lazarus 3.0, FPC 3.2.2 (apt) | GUI + qwkdump build and run; all packet tests match Windows; light/dark themes under Xvfb |
