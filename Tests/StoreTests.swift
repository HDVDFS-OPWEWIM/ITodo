import Foundation

@main struct StoreTests {
    @MainActor static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("IPlanStoreTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PlanStore(url: directory.appendingPathComponent("plans.json"))
        var count = 0
        func check(_ value: Bool, _ description: String) {
            count += 1; if !value { fputs("FAIL: \(description)\n", stderr); exit(1) }
        }
        var plan = Plan(title: "喝水", target: 3, unit: "杯")
        store.upsert(plan)
        check(store.pending.count == 1, "create shows today")
        store.update(store.items[0], action: "plus")
        check(store.items[0].entry.progress == 1 && !store.items[0].isComplete, "partial progress")
        store.update(store.items[0], action: "plus"); store.update(store.items[0], action: "plus")
        check(store.items[0].isComplete && store.pending.isEmpty, "target auto complete")
        let locked = store.db
        for action in ["minus", "toggle", "plus", "skip", "restore"] { store.update(store.items[0], action: action) }
        check(store.db == locked, "completed task ignores ordinary checkbox/count/skip actions")
        store.update(store.items[0], action: "reactivate")
        check(store.items[0].entry.progress == 0 && !store.items[0].isComplete, "explicit reactivation resets completion")
        store.update(store.items[0], action: "plus")
        store.update(store.items[0], action: "minus")
        check(store.items[0].entry.progress == 0, "pending counts still decrement")
        store.update(store.items[0], action: "skip")
        check(store.pending.isEmpty, "skip excludes pending")
        store.update(store.items[0], action: "restore")
        check(store.pending.count == 1, "restore skip")
        var paused = store.db; paused.plans[0].archived = true
        let pausedURL = directory.appendingPathComponent("legacy-paused.json")
        try DiskStore(url: pausedURL).save(paused)
        let resumed = PlanStore(url: pausedURL)
        check(resumed.items.count == 1 && !resumed.db.plans[0].archived, "legacy paused plans restored on load")
        check(resumed.db.entries == paused.entries, "pause migration retains history")
        plan.title = "喝水 · 改名"; store.upsert(plan)
        check(store.db.plans.count == 1 && store.db.plans[0].title == plan.title, "edit retains id")
        store.preferences { $0.pinned = true; $0.menuList = true; $0.theme = .dark }
        let reload = PlanStore(url: directory.appendingPathComponent("plans.json"))
        check(reload.db == store.db && reload.db.preferences.pinned && reload.db.preferences.theme == .dark, "restart persists all state")
        let legacy = try JSONDecoder().decode(Preferences.self, from: Data(#"{"stayOpen":true,"pinned":false,"menuList":true}"#.utf8))
        check(legacy.theme == .system && !legacy.pinned, "legacy stay-open does not enable pin or prevent migration")
        let hiddenLegacyNotes = try JSONDecoder().decode(Preferences.self, from: Data(#"{"showPanelNotes":false}"#.utf8))
        let visibleLegacyNotes = try JSONDecoder().decode(Preferences.self, from: Data(#"{"showPanelNotes":true}"#.utf8))
        check(Preferences().panelNoteKinds == PlanKind.allCases && legacy.panelNoteKinds == PlanKind.allCases
              && visibleLegacyNotes.panelNoteKinds == PlanKind.allCases && hiddenLegacyNotes.panelNoteKinds.isEmpty,
              "per-kind note preferences preserve the old global choice")
        check(legacy.showPanelSummary, "panel summary defaults to visible for existing data")
        store.preferences {
            $0.showPanelSummary = false
            $0.setPanelNotes(false, for: .fixed)
        }
        let restoredPanelPreferences = PlanStore(url: directory.appendingPathComponent("plans.json")).db.preferences
        check(!restoredPanelPreferences.showPanelSummary && restoredPanelPreferences.panelNoteKinds == [.deadline, .todo],
              "summary visibility and distinct note preferences survive restart")
        let deletion = PlanStore(url: directory.appendingPathComponent("deletion.json"))
        let first = Plan(title: "删除测试"), second = Plan(title: "保留测试")
        deletion.upsert(first); deletion.upsert(second)
        deletion.update(deletion.items.first { $0.plan.id == first.id }!, action: "toggle")
        deletion.update(deletion.items.first { $0.plan.id == second.id }!, action: "skip")
        deletion.deletePlan(first)
        check(deletion.db.plans.map(\.id) == [second.id], "delete removes only selected plan")
        check(deletion.db.entries.count == 1 && deletion.db.entries.keys.first!.hasPrefix(second.id.uuidString), "delete removes selected history only")
        let deletedReload = PlanStore(url: directory.appendingPathComponent("deletion.json"))
        check(deletedReload.db == deletion.db, "deletion persists on restart")
        let prior = try JSONDecoder().decode(Database.self, from: Data(contentsOf: directory.appendingPathComponent("deletion.json.backup")))
        check(prior.plans.count == 2, "delete preserves automatic previous-version backup")
        let third = Plan(title: "第三个计划")
        deletion.upsert(first); deletion.upsert(third)
        deletion.update(deletion.items.first { $0.plan.id == first.id }!, action: "toggle")
        deletion.update(deletion.items.first { $0.plan.id == third.id }!, action: "toggle")
        let batchBefore = deletion.db
        check(deletion.deletePlans([first.id, third.id]), "bulk deletion saves in a single operation")
        check(deletion.db.plans.map(\.id) == [second.id] && deletion.db.entries.count == 1, "bulk deletion retains unselected plan and record")
        let batchPrior = try JSONDecoder().decode(Database.self, from: Data(contentsOf: directory.appendingPathComponent("deletion.json.backup")))
        check(batchPrior == batchBefore, "bulk deletion backup contains every selected plan and record")
        check(PlanStore(url: directory.appendingPathComponent("deletion.json")).db == deletion.db, "bulk deletion persists after restart")
        check(!deletion.deletePlans([]), "empty bulk selection makes no change")
        deletion.preferences { $0.language = .en }
        check(Localization.isEnglish && PlanStore(url: directory.appendingPathComponent("deletion.json")).db.preferences.language == .en, "English preference applied and persists")
        deletion.preferences { $0.language = .zh }
        check(!Localization.isEnglish && L(.taskKindTodo) == "普通任务", "Chinese preference applied immediately")
        check(legacy.language == .system, "legacy preferences default to system language")
        let todos = PlanStore(url: directory.appendingPathComponent("todos.json"))
        var task = Plan(title: "整理书架", kind: .todo, rhythm: .once)
        todos.upsert(task)
        let taskID = todos.items[0].id
        todos.update(todos.items[0], action: "toggle")
        check(todos.completedSingleOccurrence(task) != nil, "completed todo has explicit reactivation entry")
        task.due = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
        todos.upsert(task)
        check(todos.items[0].id == taskID && todos.items[0].isComplete, "adding due date preserves completed todo")
        task.due = nil; todos.upsert(task)
        check(todos.items[0].isComplete && todos.items[0].id == taskID, "removing due date preserves completed todo")
        todos.now = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        check(todos.items.isEmpty, "completed todo leaves next-day pending list")
        todos.update(todos.completedSingleOccurrence(task)!, action: "reactivate")
        check(todos.pending.count == 1 && todos.db.entries.values.filter { $0.completedAt != nil }.isEmpty, "reactivation restores todo and invalidates completion statistic")
        let todoReload = PlanStore(url: directory.appendingPathComponent("todos.json"))
        check(todoReload.db == todos.db, "todo state persists across restart")
        var invalidTodo = task; invalidTodo.rhythm = .monthly
        let validData = todos.db; todos.upsert(invalidTodo)
        check(todos.db == validData && todos.error != nil, "todo cannot acquire repeat rule")
        let cleanupURL = directory.appendingPathComponent("cleanup.json")
        let cleanup = PlanStore(url: cleanupURL)
        let single = Plan(title: "已完成的普通任务", kind: .todo, rhythm: .once)
        let due = Plan(title: "已完成到期任务", kind: .deadline, rhythm: .once)
        let routine = Plan(title: "今天固定任务")
        let pending = Plan(title: "未完成的计数", target: 3)
        let skipped = Plan(title: "今天放弃的任务")
        for p in [single, due, routine, pending, skipped] { cleanup.upsert(p) }
        for p in [single, due, routine] { cleanup.update(cleanup.items.first { $0.plan.id == p.id }!, action: "toggle") }
        cleanup.update(cleanup.items.first { $0.plan.id == pending.id }!, action: "plus")
        cleanup.update(cleanup.items.first { $0.plan.id == skipped.id }!, action: "skip")
        let pendingBefore = cleanup.pending.map(\.id)
        var withHistory = cleanup.db
        let oldDate = Calendar.current.date(byAdding: .day, value: -1, to: cleanup.now)!
        let oldKey = cleanup.planner.id(routine, oldDate)
        withHistory.entries[oldKey] = Entry(progress: 1, completedAt: oldDate)
        cleanup.commit(withHistory)
        let cleanupBefore = cleanup.db
        check(cleanup.clearCompletionLogs(), "clear completion logs succeeds")
        check(cleanup.db.entries.values.allSatisfy { $0.completedAt == nil && $0.completionDetails == nil }, "clear removes every completion timestamp and snapshot")
        check(cleanup.db.entries[oldKey] == nil, "clear prunes historical fixed entries")
        check(cleanup.db.plans == cleanupBefore.plans && cleanup.db.preferences == cleanupBefore.preferences, "clear retains plans and preferences")
        check(cleanup.pending.map(\.id) == pendingBefore, "clear never resurrects completed tasks")
        check(cleanup.items.first { $0.plan.id == routine.id }!.isComplete, "today's routine stays complete after clear")
        check(cleanup.db.entries[cleanup.planner.id(pending, cleanup.now)]?.progress == 1 && cleanup.db.entries[cleanup.planner.id(skipped, cleanup.now)]?.skippedOn != nil, "clear preserves pending progress and skips")
        check(CompletionReport(db: cleanup.db, period: .thisYear, now: cleanup.now).summary.completedCount == 0, "all completion statistics disappear after clear")
        check(PlanStore(url: cleanupURL).db == cleanup.db, "cleared state survives restart")
        cleanup.update(cleanup.completedSingleOccurrence(single)!, action: "reactivate")
        check(cleanup.pending.contains { $0.plan.id == single.id }, "explicit reactivation works for compact cleared-completion markers")
        cleanup.update(cleanup.items.first { $0.plan.id == single.id }!, action: "toggle")
        check(CompletionReport(db: cleanup.db, period: .thisYear, now: cleanup.now).summary.completedCount == 1, "new completions count after clearing")
        let snapshot = cleanup.db.entries[cleanup.planner.id(single, cleanup.now)]!.completionDetails!
        var imported = single; imported.title = "另一台机器改名"
        cleanup.preferences { $0.language = .en; $0.theme = .dark }
        let local = cleanup.db
        try cleanup.applyConfiguration(PlanConfiguration(plans: [imported]))
        check(cleanup.db.plans.map(\.title) == [imported.title], "external configuration replaces only plan definitions")
        check(cleanup.db.entries == local.entries && cleanup.db.preferences == local.preferences, "external configuration preserves local records and settings")
        check(CompletionReport(db: cleanup.db, period: .thisYear, now: cleanup.now).records[0].task?.title == snapshot.title, "export retains completion-time title after configuration replaces it")
        try cleanup.applyConfiguration(PlanConfiguration(plans: []))
        check(cleanup.db.plans.isEmpty && !cleanup.db.entries.isEmpty, "empty external configuration replaces plans without deleting local logs")
        check(CompletionReport(db: cleanup.db, period: .thisYear, now: cleanup.now).records[0].task?.title == single.title, "removed plan's log retains exportable task snapshot")
        let cycles = PlanStore(url: directory.appendingPathComponent("cycles.json"))
        let older = Calendar.current.date(byAdding: .month, value: -2, to: cycles.now)!
        let repeated = Plan(title: "周期完成状态", kind: .deadline, rhythm: .monthly, start: older, created: older)
        cycles.upsert(repeated)
        for item in cycles.items { cycles.update(item, action: "toggle") }
        check(cycles.clearCompletionLogs() && cycles.pending.isEmpty, "clearing monthly logs never resurrects overdue cycles")
        cycles.now = Calendar.current.date(byAdding: .month, value: 1, to: cycles.now)!
        check(cycles.pending.count == 1, "new monthly cycle appears normally after old logs cleared")
        check(cleanup.clearCompletionLogs(), "clear also erases logs belonging to removed configurations")
        try cleanup.applyConfiguration(PlanConfiguration(plans: [single]))
        check(cleanup.pending.isEmpty, "reusing a configuration after clearing logs retains completed task state")
        cleanup.update(cleanup.completedSingleOccurrence(single)!, action: "reactivate")
        cleanup.update(cleanup.items.first { $0.plan.id == single.id }!, action: "toggle")
        let cleanBeforeFailure = cleanup.db
        try Data("bad".utf8).write(to: cleanupURL)
        check(!cleanup.clearCompletionLogs() && cleanup.db == cleanBeforeFailure, "failed cleanup retains all logs")
        do { try cleanup.applyConfiguration(PlanConfiguration(plans: [single])); check(false, "failed config should throw") }
        catch { check(cleanup.db == cleanBeforeFailure, "failed configuration write preserves local data") }
        var invalid = plan; invalid.title = ""
        let before = store.db; store.upsert(invalid)
        check(store.error != nil && store.db == before, "invalid not persisted")
        try Data("invalid".utf8).write(to: directory.appendingPathComponent("plans.json"))
        let broken = PlanStore(url: directory.appendingPathComponent("plans.json"))
        check(broken.readOnly && broken.error != nil, "corrupt file visibly protected")
        broken.upsert(plan)
        check(broken.db.plans.isEmpty, "corrupt store blocks changes")
        // Simulate disk failure after loading: changes must not appear successful in memory.
        store.upsert(Plan(title: "不会保存"))
        check(store.db == before && store.error != nil, "failed save rolls back in-memory change")
        let batchState = store.db
        check(!store.deletePlans(Set(store.db.plans.map(\.id))) && store.db == batchState, "failed bulk save preserves all plans and records")
        let localized = PlanStore(url: directory.appendingPathComponent("localized.json"))
        localized.preferences { $0.language = .zh }
        localized.upsert(Plan(title: ""))
        check(localized.error == "请填写任务名称。", "validation starts in selected Chinese")
        localized.preferences { $0.language = .en }
        check(localized.error == "Enter a task name.", "pending validation error switches to English without recreating error")
        localized.preferences { $0.language = .zh }
        check(localized.error == "请填写任务名称。", "pending validation error switches back to Chinese")
        localized.clearError()
        check(localized.error == nil, "localized issue can be dismissed")
        check(!localized.saveWorkdaySettings(hour: 7, settings: WorkdaySettings()) && localized.error == L(.errorRolloverHour), "invalid rollover produces localized feedback")
        print("PASS: \(count) state and recovery checks")
    }
}
