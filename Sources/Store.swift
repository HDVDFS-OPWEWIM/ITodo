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
        if !db.preferences.workday.enabled { return L("工作日获取：关闭") }
        if !workdayEligible { return L("工作日获取：开启（暂无计划）") }
        if workdayDecision != nil { return L("工作日获取：开启（已确认）") }
        return workdayState == .needsConfirmation ? L("工作日获取：开启（待手动确认）") : L("工作日获取：开启（同步中）")
    }
    var onChange: (() -> Void)?
    var items: [Occurrence] { workdayBlocked ? [] : planner.occurrences(db, on: now) }
    var pending: [Occurrence] { items.filter { !$0.isComplete && !planner.isSkipped($0, on: now) } }
    init(url: URL, workdayFetcher: @escaping WorkdayFetcher = { settings, date, zone in try await WorkdayClient.fetch(settings, date: date, timeZone: zone) }, retryDelays: [UInt64] = [1_000_000_000, 2_000_000_000]) {
        self.workdayFetcher = workdayFetcher; self.retryDelays = retryDelays
        disk = DiskStore(url: url)
        do { db = try disk.load(); Localization.language = db.preferences.language } catch {
            readOnly = true
            issue = .operation("无法读取本地数据，已保护原文件，暂停写入。可通过“配置 → 使用外部配置”恢复。\n{0}", error)
        }
    }
    func refresh() { now = Date(); reconcileWorkday(); onChange?() }
    func commit(_ next: Database) {
        guard !readOnly else { issue = .invalid("当前数据读取失败。请先使用有效的 JSON 配置恢复。"); return }
        do { try disk.save(next); Localization.language = next.preferences.language; db = next; reconcileWorkday(); onChange?() } catch { issue = .operation("保存失败，本次修改未生效：{0}", error) }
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
        panel.title = L("导出计划配置"); panel.prompt = L("导出")
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try configurationData().write(to: url, options: .atomic) }
        catch { issue = .operation("导出失败：{0}", error) }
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
        panel.title = L("选择计划配置"); panel.prompt = L("打开")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let configuration = try PlanConfiguration.decode(Data(contentsOf: url))
            let alert = NSAlert(); alert.messageText = L("使用外部配置替换全部计划？")
            alert.informativeText = L("将使用文件中的 {0} 个计划替换当前计划。本机完成记录、语言和外观设置保留，不会从文件导入。", configuration.plans.count)
            alert.addButton(withTitle: L("取消")); alert.addButton(withTitle: L("使用外部配置"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            try applyConfiguration(configuration)
        } catch { issue = .operation("使用配置失败：{0}", error) }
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
        alert.messageText = L("清理全部完成日志？")
        alert.informativeText = L("此操作会清空全部完成日志，之前完成任务的全部历史统计将消失。已完成的任务保持完成，现有计划、未完成进度及放弃记录保留。")
        alert.addButton(withTitle: L("取消")); alert.addButton(withTitle: L("清理完成日志"))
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
        panel.title = L("导出完成统计")
        panel.prompt = L("导出")
        panel.nameFieldStringValue = "IPlan-completions-\(report.startDate)-\(report.endDate).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try report.encoded().write(to: url, options: .atomic) }
        catch { issue = .operation("导出失败：{0}", error) }
    }
    func saveWorkdaySettings(hour: Int, settings: WorkdaySettings) -> Bool {
        guard (0...6).contains(hour) else { issue = .invalid("每日切换时间应为 00:00 至 06:00。"); return false }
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
        saveDecision(WorkdayDecision(date: date, isWorkday: isWorkday, reason: L("用户手动确认"), manual: true, fetchedAt: Date()), key: workdayKey)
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
            do { try disk.save(next); db = next } catch { issue = .operation("保存失败，本次修改未生效：{0}", error); return }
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
