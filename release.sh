#!/bin/sh
# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Builds the Linux release archive: dist/qwkreader-<version>-linux-<arch>.tar.gz
# The version comes from AppVersion in app/appconfig.pas. Needs lazbuild and fpc on PATH.
set -e
root="$(cd "$(dirname "$0")" && pwd)"

version="$(sed -n "s/.*AppVersion = '\([^']*\)'.*/\1/p" "$root/app/appconfig.pas")"
[ -n "$version" ] || { echo "AppVersion not found in app/appconfig.pas" >&2; exit 1; }
arch="$(uname -m)"

echo "QwkReader $version - building for linux-$arch"
lazbuild -B "$root/app/qwkreader.lpi" | grep -E "Error|Fatal|Linking" || true
[ -x "$root/app/bin/qwkreader" ] || { echo "reader build failed" >&2; exit 1; }
sh "$root/build-dump.sh" >/dev/null

name="qwkreader-$version-linux-$arch"
stage="$root/dist/$name"
rm -rf "$stage" "$root/dist/$name.tar.gz"
mkdir -p "$stage"
install -m 755 "$root/app/bin/qwkreader" "$root/qwkdump/bin/qwkdump" "$stage/"
strip "$stage/qwkreader" "$stage/qwkdump" 2>/dev/null || true
install -m 755 "$root/packaging/install.sh" "$stage/"
install -m 644 "$root/LICENSE" "$stage/LICENSE"
install -m 644 "$root/packaging/qwkreader.desktop" "$root/packaging/qwkreader-mime.xml" "$stage/"
install -m 644 "$root/app/icon/qwkreader-256.png" "$stage/qwkreader.png"
sed "s/{VERSION}/$version/" "$root/packaging/README.txt" > "$stage/README.txt"
# FILE_ID.DIZ (BBS file description): keep the CR/LF line endings of the original.
sed "s/{VERSION}/$version/" "$root/packaging/FILE_ID.DIZ" > "$stage/FILE_ID.DIZ"

tar -czf "$root/dist/$name.tar.gz" -C "$root/dist" "$name"
echo "Wrote $root/dist/$name.tar.gz ($(du -h "$root/dist/$name.tar.gz" | cut -f1))"

# SHA-256 checksum ("hash  filename", checkable with sha256sum -c) to publish next to the tarball.
(cd "$root/dist" && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")
echo "Wrote $root/dist/$name.tar.gz.sha256 ($(cut -d' ' -f1 "$root/dist/$name.tar.gz.sha256"))"
