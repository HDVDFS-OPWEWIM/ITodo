#!/bin/zsh
set -eu
IPLAN_ROOT="${0:A:h:h}"
mkdir -p "$IPLAN_ROOT/.cache"
export CLANG_MODULE_CACHE_PATH="$IPLAN_ROOT/.cache/clang"
/bin/zsh "$IPLAN_ROOT/Scripts/generate-localizations.command" --check
IPLAN_FIXTURES="$IPLAN_ROOT/.cache/fixtures"
if [[ "${1:-}" == "--readme" ]]; then
    IPLAN_CAPTURE="$(mktemp -d "${TMPDIR:-/tmp}/iplan-readme.XXXXXX")"
    trap 'rm -rf "$IPLAN_CAPTURE"' EXIT
    IPLAN_FIXTURES="$IPLAN_CAPTURE/fixtures"
fi
xcrun swiftc -parse-as-library -module-cache-path "$IPLAN_ROOT/.cache/swift" "$IPLAN_ROOT/Sources/Generated/Localization.generated.swift" "$IPLAN_ROOT/Sources/Localization.swift" "$IPLAN_ROOT/Sources/Workday.swift" "$IPLAN_ROOT/Sources/Core.swift" "$IPLAN_ROOT/Sources/DataExports.swift" "$IPLAN_ROOT/Sources/WorkdayClient.swift" "$IPLAN_ROOT/Tools/Fixtures.swift" -o "$IPLAN_FIXTURES"
if [[ "${1:-}" == "--readme" ]]; then
    mkdir -p "$IPLAN_ROOT/asset"
    for IPLAN_PREVIEW in today panel editor-week workday-settings stats; do
        export IPLAN_DATA_DIR="$IPLAN_CAPTURE/$IPLAN_PREVIEW-data"
        "$IPLAN_FIXTURES" "$IPLAN_DATA_DIR" --english
        export IPLAN_SMOKE_OUTPUT="$IPLAN_CAPTURE/$IPLAN_PREVIEW-en.png"
        "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test "--preview=$IPLAN_PREVIEW" --english --light
        [[ -s "$IPLAN_SMOKE_OUTPUT" ]]
        cp "$IPLAN_SMOKE_OUTPUT" "$IPLAN_ROOT/asset/"
    done
    export IPLAN_DATA_DIR="$IPLAN_CAPTURE/today-dark-data"
    "$IPLAN_FIXTURES" "$IPLAN_DATA_DIR" --english
    export IPLAN_SMOKE_OUTPUT="$IPLAN_CAPTURE/today-dark-en.png"
    "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --preview=today --english --ui-checks
    [[ -s "$IPLAN_SMOKE_OUTPUT" ]]
    cp "$IPLAN_SMOKE_OUTPUT" "$IPLAN_ROOT/asset/"
    echo "README screenshots saved to asset/"
    exit 0
fi
mkdir -p "$IPLAN_ROOT/Verification"
"$IPLAN_ROOT/.cache/fixtures" "$IPLAN_ROOT/Verification/demo"
export IPLAN_DATA_DIR="$IPLAN_ROOT/Verification/demo"
for IPLAN_PREVIEW in today todos panel plans plans-batch stats plan-stats editor-week editor-month editor-deadline editor-once editor-todo editor-todo-due; do
    export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/$IPLAN_PREVIEW.png"
    "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test "--preview=$IPLAN_PREVIEW" --light
done
export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/today-dark.png"
"$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --ui-checks

for IPLAN_PREVIEW in today panel plans-batch editor-todo editor-week editor-deadline plan-stats stats; do
    export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/$IPLAN_PREVIEW-en.png"
    "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test "--preview=$IPLAN_PREVIEW" --english --light
done
export IPLAN_DATA_DIR="$IPLAN_ROOT/Verification/empty"
export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/panel-empty.png"
"$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --preview=panel-empty --light

export IPLAN_DATA_DIR="$IPLAN_ROOT/Verification/cleanup-demo"
"$IPLAN_ROOT/.cache/fixtures" "$IPLAN_DATA_DIR"
export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/stats-cleared.png"
"$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --preview=stats-cleared --light
export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/cleanup-dialog.png"
"$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --preview=cleanup-dialog --light
export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/cleanup-dialog-en.png"
"$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test --preview=cleanup-dialog --english --light

export IPLAN_DATA_DIR="$IPLAN_ROOT/Verification/workday-demo"
"$IPLAN_ROOT/.cache/fixtures" "$IPLAN_DATA_DIR"
for IPLAN_PREVIEW in workday-settings workday-shell workday-gate panel-gate editor-workday editor-custom editor-ab-sunday editor-week-modes; do
    export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/$IPLAN_PREVIEW.png"
    "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test "--preview=$IPLAN_PREVIEW" --light
    export IPLAN_SMOKE_OUTPUT="$IPLAN_ROOT/Verification/$IPLAN_PREVIEW-en.png"
    "$IPLAN_ROOT/IPlan.app/Contents/MacOS/IPlan" --isolated --smoke-test "--preview=$IPLAN_PREVIEW" --english --light
done
