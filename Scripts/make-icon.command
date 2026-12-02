#!/bin/zsh
set -eu
IPLAN_ROOT="${0:A:h:h}"
mkdir -p "$IPLAN_ROOT/Assets" "$IPLAN_ROOT/.cache"
export CLANG_MODULE_CACHE_PATH="$IPLAN_ROOT/.cache/clang"
xcrun swift "$IPLAN_ROOT/Tools/MakeIcon.swift" "$IPLAN_ROOT/Assets"
/usr/bin/iconutil -c icns "$IPLAN_ROOT/Assets/IPlan.iconset" -o "$IPLAN_ROOT/Assets/IPlan.icns"
