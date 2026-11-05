#!/bin/zsh
set -eu
IPLAN_ROOT="${0:A:h:h}"
mkdir -p "$IPLAN_ROOT/.cache"
export CLANG_MODULE_CACHE_PATH="$IPLAN_ROOT/.cache/clang"
/bin/zsh "$IPLAN_ROOT/Scripts/generate-localizations.command" --check
export SWIFT_MODULECACHE_PATH="$IPLAN_ROOT/.cache/swift"
IPLAN_TEST="$(mktemp -d "$IPLAN_ROOT/.test.XXXXXX")"
trap 'rm -rf "$IPLAN_TEST"' EXIT
xcrun swiftc "$IPLAN_ROOT/Sources/Generated/Localization.generated.swift" "$IPLAN_ROOT/Sources/Localization.swift" "$IPLAN_ROOT/Sources/Workday.swift" "$IPLAN_ROOT/Sources/Core.swift" "$IPLAN_ROOT/Sources/DataExports.swift" "$IPLAN_ROOT/Sources/WorkdayClient.swift" "$IPLAN_ROOT/Tools/LocalizationCatalog.swift" "$IPLAN_ROOT/Tests/main.swift" -o "$IPLAN_TEST/tests"
"$IPLAN_TEST/tests"
xcrun swiftc -parse-as-library "$IPLAN_ROOT/Sources/Generated/Localization.generated.swift" "$IPLAN_ROOT/Sources/Localization.swift" "$IPLAN_ROOT/Sources/Workday.swift" "$IPLAN_ROOT/Sources/Core.swift" "$IPLAN_ROOT/Sources/DataExports.swift" "$IPLAN_ROOT/Sources/WorkdayClient.swift" "$IPLAN_ROOT/Sources/Store.swift" "$IPLAN_ROOT/Tests/StoreTests.swift" -framework AppKit -framework SwiftUI -o "$IPLAN_TEST/store-tests"
"$IPLAN_TEST/store-tests"
xcrun swiftc -parse-as-library "$IPLAN_ROOT/Sources/Generated/Localization.generated.swift" "$IPLAN_ROOT/Sources/Localization.swift" "$IPLAN_ROOT/Sources/Workday.swift" "$IPLAN_ROOT/Sources/Core.swift" "$IPLAN_ROOT/Sources/DataExports.swift" "$IPLAN_ROOT/Sources/WorkdayClient.swift" "$IPLAN_ROOT/Sources/Store.swift" "$IPLAN_ROOT/Tests/WorkdayTests.swift" -framework AppKit -framework SwiftUI -o "$IPLAN_TEST/workday-tests"
"$IPLAN_TEST/workday-tests"
xcrun swiftc -parse-as-library "$IPLAN_ROOT/Tools/LocalizationCatalog.swift" "$IPLAN_ROOT/Tests/LocalizationTests.swift" -o "$IPLAN_TEST/localization-tests"
"$IPLAN_TEST/localization-tests"
