#!/bin/zsh
set -eu
IPLAN_ROOT="${0:A:h}"
IPLAN_BUILD="$(mktemp -d "$IPLAN_ROOT/.build.XXXXXX")"
trap 'rm -rf "$IPLAN_BUILD"' EXIT
IPLAN_APP="$IPLAN_BUILD/IPlan.app"
mkdir -p "$IPLAN_APP/Contents/MacOS" "$IPLAN_APP/Contents/Resources" "$IPLAN_ROOT/.cache"
export CLANG_MODULE_CACHE_PATH="$IPLAN_ROOT/.cache/clang"
/bin/zsh "$IPLAN_ROOT/Scripts/generate-localizations.command"
export SWIFT_MODULECACHE_PATH="$IPLAN_ROOT/.cache/swift"
if [[ ! -f "$IPLAN_ROOT/Assets/IPlan.icns" ]]; then /bin/zsh "$IPLAN_ROOT/Scripts/make-icon.command"; fi
IPLAN_ARCH="$(uname -m)"
xcrun swiftc -O -parse-as-library -target "$IPLAN_ARCH-apple-macosx13.0" \
    "$IPLAN_ROOT/Sources/Generated/Localization.generated.swift" "$IPLAN_ROOT/Sources/Localization.swift" "$IPLAN_ROOT/Sources/Workday.swift" "$IPLAN_ROOT/Sources/Core.swift" "$IPLAN_ROOT/Sources/DataExports.swift" "$IPLAN_ROOT/Sources/WorkdayClient.swift" "$IPLAN_ROOT/Sources/Store.swift" \
    "$IPLAN_ROOT/Sources/WorkdayViews.swift" "$IPLAN_ROOT/Sources/SettingsViews.swift" "$IPLAN_ROOT/Sources/Views.swift" "$IPLAN_ROOT/Sources/App.swift" \
    -framework AppKit -framework SwiftUI -o "$IPLAN_APP/Contents/MacOS/IPlan"
cp "$IPLAN_ROOT/Info.plist" "$IPLAN_APP/Contents/Info.plist"
if [[ -f "$IPLAN_ROOT/Assets/IPlan.icns" ]]; then cp "$IPLAN_ROOT/Assets/IPlan.icns" "$IPLAN_APP/Contents/Resources/"; fi
codesign --force --sign - "$IPLAN_APP"
if [[ -e "$IPLAN_ROOT/IPlan.app" ]]; then mv "$IPLAN_ROOT/IPlan.app" "$IPLAN_BUILD/previous.app"; fi
mv "$IPLAN_APP" "$IPLAN_ROOT/IPlan.app"
echo "已生成：$IPLAN_ROOT/IPlan.app"
