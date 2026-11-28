QwkReader {VERSION}
An offline mail reader for BBS QWK packets
==========================================

WHAT'S IN HERE

  qwkreader / qwkreader.exe   the reader
  qwkdump / qwkdump.exe       command-line tool for inspecting packets (optional)
  README.txt                  this file
  LICENSE.txt / LICENSE       the GNU General Public License, version 3
  FILE_ID.DIZ                 short description for BBS file areas
  install.sh                  (Linux only) adds QwkReader to your applications menu

RUNNING IT

  Windows   Double-click qwkreader.exe. Nothing to install; put the folder
            anywhere you like. Windows 10 or 11, 64-bit.

  Linux     Run ./qwkreader. Needs GTK 2 (libgtk2.0-0), which normal desktop
            installs have. To add it to your applications menu and have it
            open .qwk files, run ./install.sh (no root needed; it installs
            under ~/.local). ./install.sh --uninstall removes it again.

  Open a packet with File > Open Packet (Ctrl+O). Replies you write go to the
  Reply Queue; File > Export Replies (Ctrl+E) makes the .REP file to upload to
  the BBS.

  Plain messages wrap to the window. Messages with ANSI art or drawn tables
  are shown unwrapped, 80 columns wide, and art always stays on black; the
  View menu has Word Wrap and Message Pane settings to change this.

WHERE YOUR DATA GOES

  Settings, read flags, queued replies, taglines and saved messages are kept in

    Windows   %APPDATA%\QwkReader
    Linux     ~/.config/QwkReader

PORTABLE MODE (USB stick, synced folder, ...)

  Create an empty file called settings.ini in the same folder as the program.
  QwkReader then keeps everything in that folder instead. Help > About shows
  which folder is in use.

  (Setting the QWKREADER_HOME environment variable to a folder also works, and
  takes priority over both.)

SAVED MESSAGES

  Every packet you open is saved, one file per BBS, in the "messages" folder,
  so older messages stay readable after the next packet arrives. Deleting that
  folder is safe: only the history from older packets is lost.

KEYS

  Space  page down, then next unread     N  next unread     R  reply
  E      new message                     U  mark unread     M  toggle mark
  T      grab tagline                    Ctrl+C  copy message text
  Ctrl+O open packet                     Ctrl+S  open saved messages
  Ctrl+E export replies (.REP)

LICENSE

  Copyright (C) 2026 tmccomb. QwkReader is free software under the GNU General
  Public License, version 3 or later; see the LICENSE file. It comes with
  ABSOLUTELY NO WARRANTY. The source code is on the project's GitHub page.
