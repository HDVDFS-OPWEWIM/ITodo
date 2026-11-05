#!/bin/zsh
set -eu
IPLAN_ROOT="${0:A:h:h}"
mkdir -p "$IPLAN_ROOT/.cache"
export CLANG_MODULE_CACHE_PATH="$IPLAN_ROOT/.cache/clang"
export SWIFT_MODULECACHE_PATH="$IPLAN_ROOT/.cache/swift"
IPLAN_LOCALIZATION="$(mktemp -d "$IPLAN_ROOT/.localization.XXXXXX")"
trap 'rm -rf "$IPLAN_LOCALIZATION"' EXIT
xcrun swiftc -parse-as-library "$IPLAN_ROOT/Tools/LocalizationCatalog.swift" "$IPLAN_ROOT/Tools/GenerateLocalization.swift" -o "$IPLAN_LOCALIZATION/generate"
"$IPLAN_LOCALIZATION/generate" "$IPLAN_ROOT" "$@"
