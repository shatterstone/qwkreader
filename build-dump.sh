#!/bin/sh
# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Builds the qwkdump command-line tool with Free Pascal (Linux / macOS).
# Needs: fpc 3.2.2 or later on PATH.
set -e
root="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$root/qwkdump/lib" "$root/qwkdump/bin"
fpc -Mdelphi -O2 -FcUTF8 \
    "-Fu$root/core" "-FU$root/qwkdump/lib" "-FE$root/qwkdump/bin" \
    -vew "$root/qwkdump/qwkdump.lpr" 2>&1 | grep -v 'generics\.\(collections\|dictionaries\)' || true
test -x "$root/qwkdump/bin/qwkdump"
