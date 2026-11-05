# Maintaining translations

[English README](../README.md) · [中文说明](../README.zh-CN.md) · [Development](DEVELOPMENT.md)

## One editable table

Edit [`Localization/translations.json`](../Localization/translations.json). It is a JSON array with exactly three string columns per row: **key**, **en**, and **zh**.

| key | en | zh |
| --- | --- | --- |
| `tabs.today` | Today | 今日计划 |
| `tabs.history` | History | 完成记录 |
| `action.savePlan` | Save plan | 保存计划 |

The same rows in the source file look like this:

```json
[
  { "key": "tabs.today", "en": "Today", "zh": "今日计划" },
  { "key": "tabs.history", "en": "History", "zh": "完成记录" },
  { "key": "action.savePlan", "en": "Save plan", "zh": "保存计划" }
]
```

Keys describe meaning and remain stable when wording changes. For example, changing the Chinese text for `tabs.today` does not require changing Swift code. Use namespaces such as `tabs`, `action`, `menu`, `editor`, `validation`, and `error`. Each key must have at least two dot-separated parts; parts start with a lowercase ASCII letter and may contain ASCII letters and digits.

Task kinds, page selections, and saved language identifiers remain separate enums. User-entered task titles, notes, custom units, HTTP data, and script paths are not translation keys.

## Generate the language packs

From the project root:

```sh
/bin/zsh ./Scripts/generate-localizations.command
```

The generator uses Swift and Foundation from Xcode Command Line Tools. It requires no Python, Node.js, third-party package, network connection, or account.

```text
Localization/translations.json
        ↓ Scripts/generate-localizations.command
Localization/Generated/en.json
Localization/Generated/zh.json
Sources/Generated/Localization.generated.swift
        ↓ build.command
IPlan.app
```

The JSON language packs use ordinary i18n-style objects:

```json
{
  "action.savePlan": "Save plan",
  "tabs.history": "History",
  "tabs.today": "Today"
}
```

The Swift output contains the `L10nKey` enum and both language tables. The app compiles these tables into its executable, so it needs no translation files outside its app bundle and no runtime path back to the source tree. The separate JSON packs are portable outputs for inspection or reuse in other clients.

Generated files are kept in source control for review. **Edit the source table, not the generated files.** Output ordering is deterministic, with no timestamp or local device path. Unchanged output files are not rewritten. The temporary generator executable and build directory are removed on exit, including on failure.

## Use keys in Swift

```swift
Text(L(.tabsToday))
Button(L(.actionSavePlan)) { save() }
throw DataIssue.invalid(.validationTitleRequired)
```

`tabs.today` generates `.tabsToday`; `error.fileMissing` generates `.errorFileMissing`. Swift checks these enum cases at compile time. The translation function accepts `L10nKey`, not a raw string or Chinese sentence.

Errors retain typed keys and their underlying causes. They are formatted using the selected language when displayed, including after a live language switch. Native macOS file-picker sidebar text remains controlled by the operating system.

## Placeholders and formatting

Use numbered placeholders for values supplied by Swift:

```json
{ "key": "error.save", "en": "Could not save this change: {0}", "zh": "保存失败，本次修改未生效：{0}" }
```

```swift
L(.errorSave, details)
```

Numbered placeholders start at `{0}` and have no gaps. Both languages must preserve the same placeholders, including repeated occurrences. Arguments may be reordered in a translation. Argument text is inserted literally, so a task title containing `{1}` is not interpreted as a new template.

Named tokens such as `{date}` and `{timezone}` in workday help text are preserved literally by the localization layer; the workday client handles its own request substitution. The generator also checks that these tokens agree between languages.

Use `\n` for a newline in JSON. Quotes and backslashes must use standard JSON escaping. Leading and trailing spaces in a translation are preserved; do not trim text fragments while editing. Interval singular/plural words and weekly/monthly descriptions are also maintained in the table.

## Import an exported table

A future spreadsheet or online document can use the same `key / en / zh` columns. Export its rows as a local JSON array with this schema, then run:

```sh
/bin/zsh ./Scripts/generate-localizations.command --import /path/to/exported-translations.json
```

The complete import is validated before the source table or generated files change. A valid import replaces the complete local table and regenerates all outputs. Include every existing key you intend to keep: removing or renaming a key still referenced by Swift will fail compilation.

This command imports a local JSON file. It does not connect to an online document, download a URL, or read `.xlsx` directly. An online source can be added later by exporting the same schema before this generation step. The app continues to work offline.

The current schema supports English and Chinese. Supporting another language requires extending the row schema, generator, and language selection together.

## Validate changes

```sh
/bin/zsh ./Scripts/generate-localizations.command --check
/bin/zsh ./Scripts/test.command
```

The generator rejects duplicate or malformed keys, Swift identifier collisions, missing/blank language values, unexpected columns, and inconsistent placeholders. `--check` also rejects stale or manually modified generated output without changing any files.

`build.command` regenerates resources automatically before compiling. The test and UI-verification scripts check that generated files are current before running. Regression tests cover the catalog validator, language packs, typed-key coverage, interpolation, errors, and live language switching.
