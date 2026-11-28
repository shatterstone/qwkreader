#!/bin/sh
# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Installs QwkReader for the current user: no root needed, everything under ~/.local.
#   ./install.sh              install (or update)
#   ./install.sh --uninstall  remove the program and menu entry (your mail data is kept)
set -e
here="$(cd "$(dirname "$0")" && pwd)"
bin="${XDG_BIN_HOME:-$HOME/.local/bin}"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
icon="$data/icons/hicolor/256x256/apps/qwkreader.png"

refresh() {
    command -v update-mime-database >/dev/null 2>&1 && update-mime-database "$data/mime" >/dev/null 2>&1 || true
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$data/applications" >/dev/null 2>&1 || true
}

if [ "$1" = "--uninstall" ]; then
    rm -f "$bin/qwkreader" "$bin/qwkdump" "$icon" \
          "$data/applications/qwkreader.desktop" "$data/mime/packages/qwkreader.xml"
    refresh
    echo "QwkReader removed. Your settings and saved messages in ~/.config/QwkReader were kept."
    exit 0
fi

mkdir -p "$bin" "$data/applications" "$(dirname "$icon")" "$data/mime/packages"
install -m 755 "$here/qwkreader" "$bin/qwkreader"
install -m 755 "$here/qwkdump" "$bin/qwkdump"
install -m 644 "$here/qwkreader.png" "$icon"
sed "s|^Exec=.*|Exec=$bin/qwkreader %f|" "$here/qwkreader.desktop" > "$data/applications/qwkreader.desktop"
install -m 644 "$here/qwkreader-mime.xml" "$data/mime/packages/qwkreader.xml"
refresh

echo "QwkReader installed to $bin/qwkreader"
echo "It is in your applications menu, and .qwk packets open with it."
case ":$PATH:" in
    *":$bin:"*) ;;
    *) echo "Note: $bin is not on your PATH, so type the full path to run it from a terminal." ;;
esac
