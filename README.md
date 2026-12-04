# IPlan

**Make room for what matters today.**

A local macOS planner for daily learning, steady progress, and the things that must get done.

[中文说明 →](README.zh-CN.md) · [BSD-3-Clause license](LICENSE)

## Install and run

**There is currently no signed, notarized, ready-to-download release. Build IPlan on your own Mac.**

Requirements: **macOS 13 or later** and **Xcode Command Line Tools** with the Swift compiler. The build targets the current Mac's architecture: Apple Silicon or Intel; it does not create a universal binary.

1. Download or clone this repository and open a terminal in the IPlan project root—the directory containing `build.command`.
2. Install Apple's tools if needed:

   ```sh
   xcode-select --install
   ```

3. Build and launch:

   ```sh
   /bin/zsh ./build.command
   open ./IPlan.app
   ```

The root build script is **`build.command`**. It compiles the app in a temporary directory, bundles the icon and `Info.plist`, applies a local **ad-hoc signature**, and produces `IPlan.app` beside the script. This is not an Apple Developer ID signature or notarization. Temporary build files are cleaned automatically.

You can also double-click `build.command` in Finder, then open `IPlan.app`. Once built, the complete app bundle can be copied to **Applications** and run on its own. `launch.command` is a convenience launcher after building. Quit IPlan before rebuilding. All scripts resolve paths relative to themselves; no particular checkout location is required.

## Quick start

1. **Choose a language.** Right-click the IPlan menu bar icon → **Language → English** or **中文**. The default follows the system.
2. **Add something for today.** **Add task** opens the editor on the task type selected in Today, defaulting to a general task when all types are shown. Use the adjacent arrow to choose a type directly. Put a concrete action in the title, such as “Read for 20 minutes,” then choose its schedule and save.
3. **Work from Today.** Click a task's circle to complete it. Right-click for **Skip today**, **Restore today's task**, or **Edit plan**. To undo a completion, use **Reactivate**; this also removes that completion from statistics.
4. **Keep today nearby.** Left-click the menu bar icon to toggle the mini panel. Pin it to keep it visible and above other windows; unpin it to dismiss it when you click outside or switch apps.
5. **Review and adjust.** **All plans** lets you edit, search, and delete plans, including bulk deletion. Right-click a plan → **View task statistics**. **History** shows totals, a seven-day trend, and recent completions.

The first launch starts empty. The screenshots below use isolated sample data. Closing the main window leaves IPlan in the menu bar; **⌘Q** exits it completely. There is no background service after quitting and no built-in launch-at-login setup.

## Why IPlan exists

Remembering a goal is only the beginning. Learning a language, reading regularly, or building a skill takes a small plan you can return to every day.

IPlan brings **recurring routines, everyday to-dos, and due commitments into today's plan**. Set up the practice you want to keep, see what needs your attention, and work through it at your own pace. A missed routine stays with its original day instead of becoming tomorrow's backlog. An unpaid bill stays visible until you handle it.

The focus is today: a clear list, a small progress indicator, and a menu bar panel you can keep beside your work. You choose when your planning day ends, including after midnight.

## What makes it useful

- **Works offline, stores data locally.** No account, server, cloud sync, or required network connection. The optional workday source contacts only the HTTP endpoint or runs the shell script you configure.
- **A clear view of your goals for today.** Task colors, status text, completion progress, search, and filters help you see the next useful action.
- **Three kinds of tasks with different behavior.** Daily practice, a general to-do, and a recurring bill should not all roll forward in the same way.
- **Flexible routines.** Repeat daily, on multiple weekdays, or on multiple dates each month. Support for custom workdays and alternating Saturday schedules fits less regular working weeks.
- **A day that matches your schedule.** Choose an hourly rollover from **00:00 through 06:00**. A late study session can still belong to the previous day.
- **Your own workday rules.** Use an HTTP fetch or local shell script to decide whether today is a workday, including holidays and make-up workdays.
- **Quick access on macOS.** See the pending count in the menu bar, complete tasks in the mini panel, or pin it above other windows.
- **Review what you finished.** See completion history and per-plan statistics, export structured JSON for your own LLM review, or clear completion logs.
- **Native and small in scope.** Swift, AppKit, and SwiftUI, with English and Chinese interfaces and system, light, and dark appearance. No third-party packages or additional runtime.

## Three task types

The English names below match the app's interface.

| Type | Best for | Schedule | If unfinished |
| --- | --- | --- | --- |
| **Routine task · blue** | Learn 15 words, read for 20 minutes, practice a skill | Daily, selected weekdays, or selected dates each month | Does not carry over. The next scheduled day gets its own occurrence. |
| **General task · yellow** | Organize the bookshelf, pick up a parcel | One-time; an optional due date | Stays on the list until completed. |
| **Due task · red** | Submit documents, pay rent, renew a subscription | One-time, or every 1–365 months or years | Stays overdue until completed. Each outstanding repeat cycle is retained separately. |

For example, create **Learn 15 words** as a routine on Tuesdays and Thursdays, **Pay rent** as a monthly due task, and **Organize the bookshelf** as an undated general task. All three appear in one daily workspace, each with the right rules.

### Reminders that reflect urgency and state

IPlan uses **visual reminders**: ordering, task colors, due/overdue text, and the menu bar's pending count. It currently has no system notification banners, sounds, or timed alarms.

Pending tasks are ordered as follows:

1. Overdue and due-today red tasks.
2. Today's blue routines.
3. Future one-time red tasks.
4. Yellow general tasks, including those with an optional due date.
5. Future recurring red tasks.

Due tasks at the top receive stronger date emphasis. Skipped and completed items move below pending work and become less prominent. Within each state, yellow general tasks sort by P0, P1, then P2. New and existing general tasks default to P2. Tasks of equal priority keep their usual order. An optional date on a yellow task does not promote it to red-task priority.

## How it compares

Repeating tasks and Today views already exist in other tools. IPlan's difference is the combination of **day-specific routines without carry-over, persistent due cycles, a configurable day boundary, and your own workday decision source**.

| Tool | Documented approach | IPlan's approach |
| --- | --- | --- |
| [Apple Reminders](https://support.apple.com/guide/reminders/add-or-change-reminders-remndc729e28/mac) | General reminders with dates, times, locations, repeat schedules, and priority. [Smart Lists](https://support.apple.com/guide/reminders/create-custom-smart-lists-remnfec66479/mac) collect items by criteria. | Three task types determine how items enter today's plan and what happens when the day ends. Attention is guided through the daily list and menu bar panel. |
| [Todoist](https://www.todoist.com/help/todoist/features/complete-a-task-with-a-recurring-date-dmI6SVqdP) | Completing a recurring task moves it to its next date and logs the completion. | Routines are generated for each scheduled day regardless of yesterday's completion; due tasks retain each unfinished cycle separately. |

These are workflow comparisons based on the linked official guides, not an exhaustive feature ranking. IPlan currently targets personal planning on one Mac. It has no collaboration, mobile/web client, cloud sync, or notification service.

## Customize your schedule

### Choose when today ends

Click **Settings** in the main window or choose **IPlan → Settings…** (**⌘,**). Open the **Custom Workday** tab. The **Day rollover and workday settings…** menu item opens that tab directly.

The default is **00:00**. Choose any whole hour through **06:00**. With **03:00**, November 5 at 02:59 still belongs to the November 4 plan; the next plan starts at 03:00. Routines, daily skips, due status, and workday queries share this planning date. Completion reports use actual completion timestamps.

### Decide whether today is a workday

This is optional and disabled by default. In the same settings window, enable a custom workday source and choose:

- **HTTP:** GET or POST, with JSON headers and an optional POST body. URL, headers, and body accept `{date}` and `{timezone}` placeholders.
- **Local shell script:** choose a readable script file. IPlan runs it using `/bin/zsh`, passing only the planning date as `$1` (also available as `IPLAN_DATE`). IPlan does not pass a time zone; the script decides how to handle it.

Both return JSON with a boolean:

```json
{"isWorkday": true}
```

`false` means a rest day. An optional `date` must match the requested planning date. HTTP must return 2xx; shell must exit with code 0 and print the JSON to stdout. Use **Run configuration test** before saving. Failures appear in red; a failed script shows its exit code or termination signal and stderr so you can identify the cause.

For a weekly routine, choose **Workdays (custom)** to follow that decision, or choose an **AB Week** option for alternating working Saturdays. Ordinary selected-weekday routines keep their own schedule.

If all three attempts fail, both the main window and mini panel wait for you to confirm whether today is a workday. That answer is saved until the plan day ends. Enabling this source gates the whole daily list while the decision is unknown, even if your plans use ordinary schedules. See [detailed rules](docs/BEHAVIOR.md) for timeouts, caching, and AB Week behavior.

## Keep and review your data

Data is stored in `~/Library/Application Support/IPlan/plans.json`. Each successful save retains the previous valid version as `plans.json.backup`. If the data cannot be read, IPlan protects the original file and disables writes instead of replacing it with an empty list. These are local files, not encrypted storage.

| Action | Where to find it | What it does |
| --- | --- | --- |
| Export or transfer plan definitions | **Settings → General → Configuration** | **Export configuration…** saves a JSON file of plan definitions. **Import configuration…** replaces definitions after confirmation, retaining local records and preferences. It is not a full history backup. |
| Export completed work | **History → Export completion statistics**, **Settings → General → Statistics**, or right-click the menu bar icon | Choose this month, last month, this quarter, last quarter, this half-year, or this year. Exports JSON with completion records and summaries by task, type, and day. |
| Clear completed-work logs | **Dock right-click only** → **Clear completion logs…** | After confirmation, removes completion history and past completion statistics. Completed tasks stay completed; plans, unfinished progress, and skip records remain. Previously exported files remain untouched. |

Export a completion report and give it to an LLM yourself to ask, for example: “Which routines did I complete consistently, and what should I adjust next month?” **IPlan does not call an LLM or upload the report.**

Configuration exports exclude workday URLs, headers, script paths, caches, rollover time, and interface preferences. The previous-version backup may temporarily retain logs after cleanup; a later successful save replaces it. For full storage and export semantics, see [detailed rules](docs/BEHAVIOR.md).

## Project layout and development

```text
Sources/          App, views, scheduling rules, state, persistence, and exports
Localization/     Editable key/en/zh translation table and generated JSON packs
Assets/           App icon and source icon images
asset/            Curated English README screenshots
Tests/            Scheduling, state/recovery, workday, and localization checks
Scripts/          Developer commands: tests, UI checks, icons, and localization
Tools/            Swift tools for localization, sample data, and icons
docs/             Detailed behavior and development guide
Info.plist        App metadata and minimum macOS version
build.command     Build a standalone IPlan.app
launch.command    Launch the locally built app
```

Build products, compiler caches, local data, and generated `Verification/` output are excluded by `.gitignore`. See the [development guide](docs/DEVELOPMENT.md) for the source map, verification commands, and screenshot workflow.

Translations are maintained in one `key / en / zh` JSON table. See the [translation guide](docs/LOCALIZATION.md) to edit wording, generate language packs, or import rows exported from a future online table.

## Screenshots

Real app-view captures in English, using generated sample tasks rather than personal data. Task names and notes in your own plans remain in the language you enter.

### Today's plan

![Today's plan with routines, due tasks, and general tasks](asset/today-en.png)

### A compact panel beside your work

![The pinnable mini panel](asset/panel-en.png)

### A repeatable learning routine

![Selecting weekdays for a routine](asset/editor-week-en.png)

### Your planning day and workday source

![Day rollover time and optional HTTP workday source](asset/workday-settings-en.png)

### Review completed work

![Completion history and seven-day trend](asset/stats-en.png)

### Dark appearance

![Today's plan in dark appearance](asset/today-dark-en.png)
