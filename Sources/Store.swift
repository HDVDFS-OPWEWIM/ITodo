import AppKit
import SwiftUI

@MainActor final class PlanStore: ObservableObject {
    @Published private(set) var db = Database()
    @Published var now = Date()
    @Published private(set) var issue: DataIssue?
    var error: String? { issue?.errorDescription }
    func clearError() { issue = nil }
    @Published var readOnly = false
    private let disk: DiskStore
    @Published private(set) var workdayState: WorkdaySyncState = .idle
    @Published private var workdayError: Error?
    var workdayFailure: String? { workdayError.map { Localization.errorDescription($0) } }
    var openSettings: (() -> Void)?
    private var workdayTask: Task<Void, Never>?
    private var workdayAttemptedKey: String?
    private var workdayRunningKey: String?
    private let workdayFetcher: WorkdayFetcher
    private let retryDelays: [UInt64]
    var planner: Planner { Planner(dayStartHour: db.preferences.dayStartHour, workday: db.preferences.workday.enabled ? workdayDecision?.payload : nil) }
    var planDate: Date { Planner(dayStartHour: db.preferences.dayStartHour).planningDay(now) }
    var workdayKey: String {
        let p = Planner(dayStartHour: db.preferences.dayStartHour)
        return db.preferences.workday.revision.uuidString + "/" + p.calendar.timeZone.identifier + "/" + String(p.dayStartHour) + "/" + p.planningKey(now)
    }
    var workdayDecision: WorkdayDecision? { db.workdayCache?[workdayKey] }
    var workdayEligible: Bool { !readOnly && db.preferences.workday.enabled && db.plans.contains { !$0.archived } }
    var workdayBlocked: Bool { workdayEligible && workdayDecision == nil }
    var workdayMenuTitle: String {
        if !db.preferences.workday.enabled { return L(.workdaySourceOff) }
        if !workdayEligible { return L(.workdaySourceNoPlans) }
        if workdayDecision != nil { return L(.workdaySourceReady) }
        return workdayState == .needsConfirmation ? L(.workdaySourceNeedsConfirmation) : L(.workdaySourceSyncing)
    }
    var onChange: (() -> Void)?
    var items: [Occurrence] { workdayBlocked ? [] : planner.occurrences(db, on: now) }
    var pending: [Occurrence] { items.filter { !$0.isComplete && !planner.isSkipped($0, on: now) } }
    init(url: URL, workdayFetcher: @escaping WorkdayFetcher = { settings, date, zone in try await WorkdayClient.fetch(settings, date: date, timeZone: zone) }, retryDelays: [UInt64] = [1_000_000_000, 2_000_000_000]) {
        self.workdayFetcher = workdayFetcher; self.retryDelays = retryDelays
        disk = DiskStore(url: url)
        do { db = try disk.load(); Localization.language = db.preferences.language } catch {
            readOnly = true
            issue = .operation(.errorDatabaseRead, error)
        }
    }
    func refresh() { now = Date(); reconcileWorkday(); onChange?() }
    func commit(_ next: Database) {
        guard !readOnly else { issue = .invalid(.errorDatabaseProtected); return }
        do { try disk.save(next); Localization.language = next.preferences.language; db = next; reconcileWorkday(); onChange?() } catch { issue = .operation(.errorSave, error) }
    }
    func upsert(_ plan: Plan) {
        if let key = plan.validationKey { issue = .invalid(key); return }
        var next = db
        snapshotLegacyCompletions(in: &next)
        if let index = next.plans.firstIndex(where: { $0.id == plan.id }) { next.plans[index] = plan }
        else { next.plans.append(plan) }
        commit(next)
    }
    func deletePlan(_ plan: Plan) { _ = deletePlans([plan.id]) }
    @discardableResult func deletePlans(_ ids: Set<UUID>) -> Bool {
        guard !ids.isEmpty else { return false }
        var next = db
        next.plans.removeAll { ids.contains($0.id) }
        let prefixes = Set(ids.map { $0.uuidString })
        next.entries = next.entries.filter { !prefixes.contains(String($0.key.prefix(36))) }
        guard next != db else { return false }
        commit(next)
        return db == next
    }
    func update(_ item: Occurrence, action: String) {
        var next = db, entry = next.entries[item.id] ?? Entry()
        // A completed occurrence is immutable through ordinary click/count/skip actions.
        guard !entry.isComplete || action == "reactivate" else { return }
        switch action {
        case "reactivate":
            guard entry.isComplete else { return }
            entry.progress = 0; entry.completedAt = nil; entry.skippedOn = nil; entry.completionCleared = nil; entry.completionDetails = nil
        case "toggle":
            entry.progress = item.plan.target; entry.completedAt = now; entry.skippedOn = nil
        case "plus":
            entry.progress = min(item.plan.target, entry.progress + 1); entry.skippedOn = nil
            if entry.progress >= item.plan.target { entry.completedAt = now }
        case "minus": entry.progress = max(0, entry.progress - 1); entry.completedAt = nil
        case "skip": entry.skippedOn = planner.planningKey(now); entry.completedAt = nil; entry.progress = 0
        case "restore": entry.skippedOn = nil
        default: return
        }
        if entry.completedAt != nil { entry.completionDetails = CompletionDetails(plan: item.plan, key: item.id) }
        next.entries[item.id] = entry; commit(next)
    }
    func completedSingleOccurrence(_ plan: Plan) -> Occurrence? {
        guard plan.kind == .todo || (plan.kind == .deadline && plan.rhythm == .once) else { return nil }
        let date = plan.kind == .todo ? (plan.due ?? plan.created) : plan.start
        let id = planner.id(plan, date)
        guard let entry = db.entries[id], entry.isComplete else { return nil }
        return Occurrence(plan: plan, date: date, entry: entry, id: id)
    }
    func preferences(_ change: (inout Preferences) -> Void) {
        var next = db; change(&next.preferences); commit(next)
    }
    private func snapshotLegacyCompletions(in next: inout Database) {
        for (key, entry) in next.entries where entry.completedAt != nil && entry.completionDetails == nil {
            if let plan = next.plans.first(where: { key.hasPrefix($0.id.uuidString + "/") }) {
                next.entries[key]?.completionDetails = CompletionDetails(plan: plan, key: key)
            }
        }
    }
    func configurationData() throws -> Data { try PlanConfiguration(plans: db.plans).encoded() }
    func exportConfiguration() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "IPlan-config-\(planner.key(now)).json"
        panel.title = L(.panelExportConfiguration); panel.prompt = L(.actionExport)
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try configurationData().write(to: url, options: .atomic) }
        catch { issue = .operation(.errorExport, error) }
    }
    func applyConfiguration(_ configuration: PlanConfiguration) throws {
        try configuration.validate()
        var next = db
        snapshotLegacyCompletions(in: &next)
        next.plans = configuration.plans
        next.restoreLegacyPausedPlans()
        // Only the plan definitions change; local records and preferences remain local.
        if readOnly && FileManager.default.fileExists(atPath: disk.url.path) {
            let recovery = disk.url.appendingPathExtension("unreadable-\(UUID().uuidString)")
            try FileManager.default.copyItem(at: disk.url, to: recovery)
            try FileManager.default.removeItem(at: disk.url)
        }
        try disk.save(next)
        db = next; readOnly = false; issue = nil; reconcileWorkday(); onChange?()
    }
    func importConfiguration() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        panel.title = L(.panelChooseConfiguration); panel.prompt = L(.actionOpen)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let configuration = try PlanConfiguration.decode(Data(contentsOf: url))
            let alert = NSAlert(); alert.messageText = L(.configurationReplaceTitle)
            alert.informativeText = L(.configurationReplaceMessage, configuration.plans.count)
            alert.addButton(withTitle: L(.actionCancel)); alert.addButton(withTitle: L(.actionUseConfiguration))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            try applyConfiguration(configuration)
        } catch { issue = .operation(.errorConfigurationApply, error) }
    }
    @discardableResult func clearCompletionLogs() -> Bool {
        var next = db
        let today = planner.planningKey(now)
        for (key, entry) in db.entries where entry.completedAt != nil {
            let plan = db.plans.first { key.hasPrefix($0.id.uuidString + "/") }
            let kind = plan?.kind ?? entry.completionDetails?.kind
            if kind == .fixed && String(key.suffix(10)) < today {
                next.entries.removeValue(forKey: key)
            } else {
                next.entries[key] = Entry(completionCleared: true)
            }
        }
        guard next != db else { return false }
        commit(next)
        return next == db
    }
    func makeClearCompletionAlert() -> NSAlert {
        let alert = NSAlert(); alert.alertStyle = .warning
        alert.messageText = L(.cleanupTitle)
        alert.informativeText = L(.cleanupMessage)
        alert.addButton(withTitle: L(.actionCancel)); alert.addButton(withTitle: L(.actionClearLogs))
        return alert
    }
    func confirmClearCompletionLogs() {
        guard makeClearCompletionAlert().runModal() == .alertSecondButtonReturn else { return }
        clearCompletionLogs()
    }
    func exportCompletionReport(_ period: CompletionPeriod) {
        refresh()
        let report = CompletionReport(db: db, period: period, now: now)
        let panel = NSSavePanel()
        panel.title = L(.menuExportCompletions)
        panel.prompt = L(.actionExport)
        panel.nameFieldStringValue = "IPlan-completions-\(report.startDate)-\(report.endDate).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try report.encoded().write(to: url, options: .atomic) }
        catch { issue = .operation(.errorExport, error) }
    }
    func saveWorkdaySettings(hour: Int, settings: WorkdaySettings) -> Bool {
        guard (0...6).contains(hour) else { issue = .invalid(.errorRolloverHour); return false }
        if let key = settings.validationKey { issue = .invalid(key); return false }
        var next = db
        var revised = settings
        if revised != db.preferences.workday || hour != db.preferences.dayStartHour { revised.revision = UUID() }
        next.preferences.dayStartHour = hour; next.preferences.workday = revised
        commit(next)
        return db.preferences.dayStartHour == hour && db.preferences.workday == revised
    }
    func confirmWorkday(_ isWorkday: Bool) {
        guard workdayEligible else { return }
        workdayTask?.cancel(); workdayTask = nil; workdayRunningKey = nil
        let date = Planner(dayStartHour: db.preferences.dayStartHour).planningKey(now)
        saveDecision(WorkdayDecision(date: date, isWorkday: isWorkday, reason: L(.workdayConfirmedManually), manual: true, fetchedAt: Date()), key: workdayKey)
    }
    private func saveDecision(_ decision: WorkdayDecision, key: String) {
        var next = db
        var cache = next.workdayCache ?? [:]; cache[key] = decision
        let retained = cache.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(64)
        next.workdayCache = Dictionary(uniqueKeysWithValues: retained.map { ($0.key, $0.value) })
        commit(next)
        if workdayDecision != nil { workdayState = .ready; workdayError = nil }
        else { workdayState = .needsConfirmation; workdayError = issue }
    }
    func reconcileWorkday(force: Bool = false) {
        let key = workdayKey
        if workdayRunningKey != nil && (workdayRunningKey != key || !workdayEligible || force) {
            workdayTask?.cancel(); workdayTask = nil; workdayRunningKey = nil
        }
        guard workdayEligible else { workdayState = .idle; workdayAttemptedKey = nil; return }
        if force {
            workdayAttemptedKey = nil
            var next = db; next.workdayCache?.removeValue(forKey: key)
            // Commit the invalidation once; a matching in-flight job remains deduplicated.
            do { try disk.save(next); db = next } catch { issue = .operation(.errorSave, error); return }
        }
        if workdayDecision != nil { workdayState = .ready; return }
        guard workdayRunningKey != key, workdayAttemptedKey != key else { return }
        let settings = db.preferences.workday
        let date = Planner(dayStartHour: db.preferences.dayStartHour).planningKey(now)
        let zone = Planner().calendar.timeZone.identifier
        workdayRunningKey = key; workdayAttemptedKey = key; workdayState = .syncing(1); workdayError = nil
        let fetch = workdayFetcher, delays = retryDelays
        workdayTask = Task { [weak self] in
            for attempt in 0...delays.count {
                guard let self, !Task.isCancelled, self.workdayKey == key, self.workdayEligible else { return }
                self.workdayState = .syncing(attempt + 1)
                do {
                    if attempt > 0 { try await Task.sleep(nanoseconds: delays[attempt - 1]) }
                    let payload = try await fetch(settings, date, zone)
                    guard !Task.isCancelled, self.workdayKey == key, self.workdayEligible else { return }
                    self.workdayRunningKey = nil; self.workdayTask = nil
                    self.saveDecision(WorkdayDecision(date: date, isWorkday: payload.isWorkday, reason: payload.reason, manual: false, fetchedAt: Date()), key: key)
                    return
                } catch {
                    guard !Task.isCancelled, self.workdayKey == key, self.workdayEligible else { return }
                    self.workdayError = error
                }
            }
            guard let self, self.workdayKey == key else { return }
            self.workdayRunningKey = nil; self.workdayTask = nil; self.workdayState = .needsConfirmation
            self.onChange?()
        }
        onChange?()
    }
    func stopWorkdaySync() { workdayTask?.cancel(); workdayTask = nil; workdayRunningKey = nil }

}
