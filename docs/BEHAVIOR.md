# Scheduling and data reference

[English README](../README.md) · [中文说明](../README.zh-CN.md) · [Development](DEVELOPMENT.md)

This reference preserves the scheduling, storage, and compatibility details behind the shorter README. The implementation in `Sources/` is the source of truth.

## Planning days

The planning day uses the current system time zone and a configurable rollover hour, from 00:00 through 06:00. Before that hour, the previous planning date continues. The same date controls routines, daily skip state, due/overdue status, and workday queries.

While running, the app schedules the next boundary and refreshes every 30 seconds as a fallback. Wake, calendar-day, and time-zone events also refresh the list; opening the window or panel refreshes it too. After quitting, no background job runs. The next launch calculates the current planning day again.

Completion timestamps remain actual timestamps. Calendar-period report exports use local Gregorian calendar boundaries, independently of the rollover hour. Changing the system time zone recalculates the planning day and workday-source cache key.

## Task occurrences

### General tasks

General tasks are one-time items. A due date is optional and does not change their yellow type or sorting category. A task has one stable occurrence across days: changing or removing its due date does not reset completion state.

Unfinished items remain visible. **Skip today** removes an item from today's pending count, but it returns on the next planning day. A completed item remains at the bottom of the day it was completed, then leaves Today. Use **All plans → right-click → Reactivate** to reopen it later.

### Routines

Routines support daily repetition, multiple selected weekdays, and multiple selected dates from 1–31 each month. They start no earlier than their start date and creation planning date; creating one does not generate a backlog for earlier days.

Each scheduled day is independent. An unfinished or skipped routine does not carry forward. Missing dates in monthly selections are skipped: a routine on the 31st does not move to the 30th.

The editor currently creates one-check completions: put “Learn 15 words” or “Drink 3 glasses of water” in the title, then mark it complete once. Legacy multi-count targets remain supported in stored plans and may show increment/decrement controls. Reaching a legacy target counts as one completion in statistics.

Weekday shortcuts select Mon–Fri or the weekend; they do not infer holidays. Monthly selections offer Reset and Invert; at least one day must be selected.

### Due tasks

Due tasks require a date. New tasks are one-time by default; the editor optionally repeats monthly or yearly with an interval from 1–365. Monthly and yearly choices are mutually exclusive; click the selected choice again to disable repetition.

The current cycle is actionable as soon as the task is created, even before its due date. Completing it early does not reveal the next cycle immediately: that cycle becomes available after the current due day ends. Each unfinished overdue cycle stays independently visible alongside the current one.

Dates retain their original anchor. A monthly January 31 deadline becomes February 28 (or 29), then March 31. A yearly February 29 deadline uses February 28 in non-leap years and returns to February 29 in a leap year. This differs from monthly routines, which skip absent dates.

The due day remains available throughout its planning day; it becomes overdue on the next planning day. **Skip today** is temporary, not completion or cancellation of a cycle.

### Ordering and actions

Pending items come first, followed by skipped items, then completed items. Within each state the order is: due/overdue red tasks, blue routines, future one-time red tasks, yellow general tasks, future recurring red tasks. Yellow general tasks within the same state sort by P0, P1, then P2. An absent priority defaults to P2. Priority values from the earlier routine-only feature are ignored. Within the same category and priority, dates sort earlier first, followed by titles and stable identifiers.

Clicking a circle completes an item. Completed circles are read-only; **Reactivate** explicitly resets progress and invalidates the original completion and its statistics. A historical routine record still belongs to its original scheduled date; reopening it does not move it into today.

Right-click a task for completion, skipping/restoration, and editing. **All plans** also supports single and bulk deletion. Deleting a plan deletes its associated records; a batch is saved once with the previous database retained as a backup. Changing the search clears the selection to avoid deleting hidden results. Saving must succeed before changes appear in memory.

List movement respects macOS Reduce Motion. Task text follows light/dark appearance, while completed and skipped items receive less emphasis. There are no system notification banners or sound reminders.

## Workday sources

Custom workday sources are optional and off by default. Once enabled, a source runs when at least one plan exists, regardless of whether that plan uses custom workday rules. The entire daily list waits while the current date is unresolved. No plans means no automatic query.

### HTTP and shell contract

- HTTP supports HTTP/HTTPS, GET/POST, string-valued JSON headers, and a POST body. `{date}` and `{timezone}` are expanded in URL, headers, and body; the URL time-zone value is percent-encoded.
- Shell executes a selected readable file via `/bin/zsh`, passing only the planning date as the literal argument `$1`, also available as `IPLAN_DATE`. IPlan supplies no time-zone argument or dedicated time-zone environment variable; the script controls its own time zone. Scripts that previously read the second positional argument must handle the time zone themselves. No shell command is constructed by concatenating configuration text.
- Return `{"isWorkday":true}` or `{"isWorkday":false}`. `isWorkday` must be a JSON boolean, not a number or string. An optional `date` must match the requested `YYYY-MM-DD` planning date. An optional `reason` can describe the decision.
- HTTP must return 2xx. Shell must exit 0 with the JSON on stdout; the exit code itself is not a workday/rest-day signal. Convert a differently shaped API response in your own script if needed. An obsolete `override` field is ignored.
- Each attempt has an 8-second limit, with three attempts and 1- then 2-second retry delays. HTTP responses and shell output are limited to 64 KB. Cancellation, timeout, and app shutdown terminate tracked shell process groups, including children.
- **Run configuration test** runs one test without setting today's decision. It executes the configured request or script. Failures appear in red and can be selected and copied. Failed scripts report their exit code or termination signal, followed by stderr when available (up to 4,096 characters, with an ellipsis if truncated). App messages follow the selected interface language; script diagnostics retain their original text. Stderr alone does not fail a script that exits 0 and returns valid JSON on stdout.

If all attempts fail, both windows show a confirmation overlay. Choose workday or rest day to release the list. The manual decision is saved until this planning day ends, including across restarts. Background failure does not open a window on its own. Use **Refresh today's workday status** to query again.

The local cache retains at most 64 decisions. Its key includes settings revision, time zone, rollover hour, and planning date. Changes invalidate the matching result; late requests cannot overwrite a manual decision or a newer date.

### Weekly modes and AB Week

With a source enabled, a weekly routine offers four mutually exclusive choices:

| Mode | Behavior |
| --- | --- |
| Selected weekdays | Uses the selected weekdays, independent of the source result. Switching back restores the previous weekday selection. |
| Workdays (custom) | Uses the confirmed boolean directly on any weekday. |
| AB Week: Sat + Sun off | This week has Saturday and Sunday off; next week works Saturday and rests Sunday. |
| AB Week: Sun off | This week works Saturday and rests Sunday; next week rests both days. |

The AB buttons describe the week at editing time. In either AB mode, Mon–Fri follows the source result, Saturdays alternate from a stored Monday date anchor, and Sundays are off. A manual confirmation takes precedence over all AB rules for that day. Alternation crosses year boundaries without relying on odd/even week numbers.

With the custom source disabled, existing custom-workday plans use Mon–Fri, and existing AB plans retain Saturday alternation. Plan configuration exports retain weekly modes and their date anchors, but exclude the source configuration itself.

## Windows, menus, and preferences

Left-click the menu bar icon to toggle the mini panel. Right-click it for the application menu. The Dock menu also offers app controls; neither menu duplicates the task list. Tasks are operated in the main window or panel.

Pin keeps the mini panel visible and floating above other windows. Unpin restores auto-dismiss on outside clicks and app switching. Closing the main window hides it and leaves the menu bar process running. Use **Open main window** or reopen from the Dock to restore it; **⌘Q** quits completely.

Open Settings from the main window, the IPlan application menu, or with **⌘,**. General controls language and appearance, imports and exports plan configuration, and opens or exports completion statistics. Quick Window controls pinning, the encouragement and progress summary, and note visibility separately for each task type. The summary changes at the plan-day boundary, plays all ten phrases in each cycle, and avoids repeats across consecutive days. A previous global note setting applies to all three types on upgrade. Custom Workday controls day rollover and the workday source. Save workday changes in that tab, then use Done to close Settings. Language, appearance, and configuration shortcuts are available in the menu bar, Dock, and IPlan application menus, along with a shortcut directly to Workday. The History page and menu bar right-click menu also export completion reports. Completion-log cleanup is in the Dock right-click menu only.

English and Chinese apply to interface text, forms, dates, and native menus immediately. Task titles and notes remain user input. Language, appearance, and Pin preferences persist locally and are not transferred with plan configurations.

## Storage and recovery

| File | Purpose |
| --- | --- |
| `~/Library/Application Support/IPlan/plans.json` | Live plans, entries, preferences, and workday cache. This is not disposable cache data. |
| `plans.json.backup` in the same directory | The previous validated database, replaced on the next successful save. |
| `plans.json.unreadable-<UUID>` | A preserved unreadable file when recovery through an external configuration is performed. |
| Manually exported JSON | Independent files saved to the location you choose; never automatically cleaned. |

The app uses validated JSON and atomic writes. It creates the data directory with owner-only permissions and applies owner read/write permissions to database and backup files. It does not encrypt them. Workday headers may contain credentials; these remain in local storage and are excluded from configuration exports.

A failed save reports an error and retains the previous in-memory state. An unreadable database puts the app into a protected, read-only state. Applying a valid external configuration can recover plan definitions after preserving the unreadable original; it does not reconstruct lost history.

There is no automatic monthly/yearly partitioning, scheduled log cleanup, or full-history cloud backup. For a complete local backup, quit IPlan and copy the data directory yourself.

## Two distinct exports

### Plan configuration

**Configuration → Export configuration…** writes `iplan-configuration`, version 2, with ISO 8601 dates. It contains all plan definitions and stable IDs, including notes, rules, dates, weekly modes, and legacy targets. It excludes progress, completions, skips, local preferences, workday credentials, and cache.

**Use external configuration…** confirms before replacing all definitions. Local records and preferences remain. Records for a definition omitted from the imported file can still appear in completion exports through their stored snapshots. This differs from deleting a plan in All plans, which removes its records.

Version 1 configuration and the plan definitions in legacy full-database JSON remain readable. Legacy full-database preferences and records are ignored on import. Older apps reject version 2 to avoid silently losing new weekly rules. Completion reports cannot be imported as configurations.

### Completion report

**Menu bar right-click → Export completion statistics** writes `iplan-completion-report`, version 1. Supported ranges:

| Range | Inclusive local dates |
| --- | --- |
| This month to date | First of this month through today |
| Last month | Complete previous calendar month |
| This quarter to date | Start of the current calendar quarter through today |
| Last quarter | Complete previous calendar quarter |
| This half-year to date | January 1 or July 1 through today |
| This year to date | January 1 through today |

Filtering uses actual completion timestamps, local time zone, and Gregorian calendar boundaries. It never includes records later than the export instant. Empty periods produce valid reports with zero totals.

Reports include generation time, time zone, date bounds, total completions, active days, summaries by task/type/date, and individual records. Task snapshots contain title, note, type, ID, and scheduled date where applicable. Type identifiers are `fixed`, `deadline`, and `todo`.

New completions save snapshots. Older completions gain snapshots before a plan edit or configuration replacement when a matching plan still exists; before that, they can only use the current definition. No LLM is called by the app. Share reports with an external analysis tool only if you choose to do so.

## Completion-log cleanup

**Dock right-click → Clear completion logs…** requires confirmation. It removes completion timestamps, snapshots, and historical completion statistics. Historical fixed-task completion entries are removed; minimal markers keep other completed occurrences closed. Plans, unfinished progress, and skip records remain. New completions start contributing to statistics again.

Cleanup does not delete exported files, plan definitions, or every historical entry. The previous-version backup may still contain pre-cleanup records until a later successful save replaces it.

## Compatibility notes

- Legacy paused plans are restored when loaded or imported; pause controls have been removed. Records remain.
- Legacy multi-count targets continue to work, but the current editor does not create or edit target counts.
- Legacy daily/weekly due-task recurrence continues to run. Saving edits requires choosing one-time, monthly, or yearly; cancelling preserves the old schedule.
- Legacy stay-open/menu-list preferences no longer change ordinary menu bar clicking or override the Pin control.
- UI and automated checks do not substitute for extended manual use across multiple days.
