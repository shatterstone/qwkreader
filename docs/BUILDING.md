# Building and installing QwkReader

Prerequisites, install and build instructions for each platform, kept up to date as the project is
built and tested.

QwkReader has two programs:

| Program | What it is |
|---|---|
| `qwkreader` / `qwkreader.exe` | the reader (Lazarus GUI) |
| `qwkdump` / `qwkdump.exe` | command-line tool for inspecting packets and testing |

---

## Running QwkReader (end users)

### Windows

- **Supported:** Windows 10 or 11, 64-bit. (Dark mode needs Windows 10 1903 or later.)
- **Install:** unzip `qwkreader-<version>-win64.zip` anywhere and run `qwkreader.exe`. It is a single file;
  nothing else to install. To remove it, delete the folder (and `%APPDATA%\QwkReader` for your data).
- **SQLite** (saved messages / history): uses Windows' built-in `winsqlite3.dll`. A `sqlite3.dll`
  placed next to the exe is used instead if present. Without either, the reader still works,
  just without history.
- **Data folder:** `%APPDATA%\QwkReader` (settings, read flags, reply queue, taglines, saved messages).
  Set `QWKREADER_HOME` to use another folder, or use portable mode (below).
- **Optional:** a Px437 IBM VGA font from the *Ultimate Oldschool PC Font Pack* for an authentic
  message view; picked up automatically if installed.

### Linux

Tested on **Linux Mint 22.1** (Ubuntu 24.04 base), x86-64.

- **Runtime libraries** (present on any normal desktop install):
  - GTK 2: `libgtk2.0-0` (the LCL's default widgetset)
  - SQLite 3: `libsqlite3-0` (optional; without it there is no message history)
  - X11 (or XWayland)
- **Install:** extract `qwkreader-<version>-linux-x86_64.tar.gz` and run `./qwkreader`, or run
  `./install.sh` to install it for your user under `~/.local` (no root): program, icon, applications
  menu entry, and `.qwk` files opening in QwkReader. `./install.sh --uninstall` removes it.
- **Data folder:** `~/.config/QwkReader/` (or `QWKREADER_HOME`, or portable mode).
- **Fonts:** uses DejaVu Sans Mono / Liberation Mono for the message view; a Px437 VGA font is
  used if installed.
- **Themes:** *System* follows the desktop's GTK theme. *Dark* recolors QwkReader's own lists and
  panels; menus and scrollbars stay with the GTK theme.

### Portable mode (both platforms)

Put a file named `settings.ini` (it can be empty) in the same folder as the program, and QwkReader
keeps all its data in that folder instead: handy on a USB stick or a synced folder. Help > About
shows which folder is in use. `QWKREADER_HOME`, if set, takes priority.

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
     .\lazarus-4.8-fpc-3.2.2-win64.exe /CURRENTUSER /DIR="C:\lazarus"
     ```
   - About 1.3 GB installed.
2. **Build the reader:**
   ```powershell
   C:\lazarus\lazbuild.exe app\qwkreader.lpi
   ```
   Output: `app\bin\qwkreader.exe` (about 3.3 MB).
3. **Build qwkdump** (optional):
   ```powershell
   .\build-dump.ps1
   ```
   Output: `qwkdump\bin\qwkdump.exe`. The script finds `fpc.exe` via the `FPC` environment
   variable, then `PATH`, then `C:\lazarus`, `D:\lazarus` and `%LOCALAPPDATA%\Programs\lazarus`.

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
   lazbuild app/qwkreader.lpi
   ```
   Output: `app/bin/qwkreader` (about 3.6 MB). The first build also compiles the LCL, so
   it takes a minute; later builds take seconds.
3. **Build qwkdump** (optional):
   ```sh
   ./build-dump.sh
   ```
   Output: `qwkdump/bin/qwkdump`.

**For testing without a display** (e.g. on a server over SSH) these were also installed:
`xvfb` (virtual X display), `xdotool` (clicking), `imagemagick` (screenshots). They are not needed
to build or run QwkReader on a desktop.

### Making a release

The version number lives in one place: `AppVersion` in `app/appconfig.pas`. The release scripts do a
clean build of both programs and package them with a `README.txt` for users (`packaging/README.txt`):

| Platform | Command | Output |
|---|---|---|
| Windows | `.\release.ps1` | `dist\qwkreader-<version>-win64.zip` (flat, no folder inside): FILE_ID.DIZ, README.txt, qwkreader.exe, qwkdump.exe, LICENSE.txt (about 1.4 MB) |
| Linux | `./release.sh` | `dist/qwkreader-<version>-linux-x86_64.tar.gz`: both binaries (stripped), README.txt, FILE_ID.DIZ, LICENSE, `install.sh`, desktop entry, MIME type, icon (about 1.9 MB) |

`release.ps1` finds `lazbuild.exe` via `-Lazbuild`, the `LAZBUILD` environment variable, `PATH` or the usual
Lazarus folders. Each script also writes a `.sha256` checksum next to its archive (`hash  filename`, the `sha256sum` format).
Upload the two archives and their `.sha256` files to the GitHub release.

`packaging/FILE_ID.DIZ` is the description BBS file areas show for the upload: plain ASCII, at most 10 lines of 45 characters, CR/LF endings, `{VERSION}` filled in. `release.ps1` checks those limits. The zip is flat so BBS software finds it at the top level.

### Not yet tried

- **macOS** (Lazarus with the Cocoa widgetset). Expected to build with `lazbuild --ws=cocoa`;
  untested.
- **Other Linux widgetsets** (Qt5/Qt6 via `lazbuild --ws=qt5`); untested.
- **Static SQLite** (one self-contained binary that never needs the system SQLite): possible, needs a
  C compiler to build `sqlite3.o` per platform; not set up.

---

## Signed commits

The maintainer's clone signs commits and tags with an SSH key (`gpg.format=ssh`, `commit.gpgsign=true`,
`tag.gpgsign=true` in the repository's own git config); the public key is registered on GitHub as a signing key,
so commits show as Verified. To check signatures locally, point `gpg.ssh.allowedSignersFile` at a file listing
`<email> namespaces="git" <public key>` and run `git log --show-signature`.

---

## Tested configurations

| Date | Platform | Toolchain | Result |
|---|---|---|---|
| 2026-11-27 | Windows 11 (10.0.26300), x64 | Lazarus 4.8, FPC 3.2.2 | GUI + qwkdump build and run; light/dark/system themes |
| 2026-11-27 | Linux Mint 22.1, x86-64, GTK 2 | Lazarus 3.0, FPC 3.2.2 (apt) | GUI + qwkdump build and run; all packet tests match Windows; light/dark themes under Xvfb |
| 2026-11-27 | both of the above | release scripts | zip and tarball built; portable mode on both; `install.sh` install, `.qwk` association and uninstall on Linux |
