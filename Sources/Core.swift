import Foundation

enum PlanKind: String, Codable, CaseIterable { case fixed, deadline, todo
    var title: String { switch self { case .fixed: return L("固定任务"); case .deadline: return L("到期任务"); case .todo: return L("普通任务") } }
}
enum Rhythm: String, Codable, CaseIterable { case daily, weekly, monthly, yearly, once
    var title: String {
        switch self { case .daily: return L("每天"); case .weekly: return L("每周"); case .monthly: return L("每月"); case .yearly: return L("每年"); case .once: return L("不重复") }
    }
}
struct Plan: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var note = ""
    var kind: PlanKind = .fixed
    var rhythm: Rhythm = .daily
    var interval = 1
    var weekdays: [Int] = [2, 3, 4, 5, 6] // Calendar: Sunday = 1
    var monthDays: [Int] = [1]
    var start = Date()
    var target = 1
    var unit = "times" // Stable stored unit; translate only when presenting it.
    var archived = false
    var created = Date()
    var weeklyMode: WeeklyMode? = nil
    var weekAnchor: String? = nil
    var due: Date? = nil // Optional deadline for a one-time TODO; absent in older files.
    var ruleText: String {
        if kind == .todo { return due == nil ? L("普通任务 · 无截止日期") : L("普通任务 · 有截止日期") }
        if kind == .fixed {
            switch rhythm {
            case .weekly:
                if let weeklyMode { return weeklyMode.isAB ? L("AB 周（周六隔周上班）") : weeklyMode.title }
                let names = [1: L("日"), 2: L("一"), 3: L("二"), 4: L("三"), 5: L("四"), 6: L("五"), 7: L("六")]
                return L("每周") + (Localization.isEnglish ? " · " : "") + weekdays.sorted().map { names[$0] ?? "" }.joined(separator: Localization.isEnglish ? ", " : "、")
            case .monthly: return L("每月 ") + monthDays.sorted().map(String.init).joined(separator: Localization.isEnglish ? ", " : "、") + L(" 日")
            default: return L("每天")
            }
        }
        if rhythm == .once { return L("到期一次 · 不重复") }
        let dimension: String
        switch rhythm { case .daily: dimension = L("天"); case .weekly: dimension = L("周"); case .monthly: dimension = L("个月"); case .yearly: dimension = L("年"); case .once: dimension = L("次") }
        return L("每 {0} {1}到期", interval, Localization.isEnglish && interval == 1 ? String(dimension.dropLast()) : dimension)
    }
    var validationError: String? { validationKey.map { L($0) } }
    var validationKey: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写任务名称。" }
        if title.count > 120 { return "任务名称最多 120 个字符。" }
        if !(1...999).contains(target) { return "每日目标应为 1–999。" }
        if !(1...365).contains(interval) { return "重复间隔应为 1–365。" }
        if kind == .todo && rhythm != .once { return "普通任务不能设置重复周期。" }
        if kind == .fixed {
            if ![Rhythm.daily, .weekly, .monthly].contains(rhythm) { return "固定计划请选择每天、每周或每月。" }
            if rhythm == .weekly && weeklyMode == nil && (weekdays.isEmpty || weekdays.contains(where: { !(1...7).contains($0) })) { return "请至少选择一周中的一天。" }
            if rhythm == .monthly && (monthDays.isEmpty || monthDays.contains(where: { !(1...31).contains($0) })) { return "请至少选择一个有效日期。" }
        }
        return nil
    }
}
struct Entry: Codable, Equatable {
    var progress = 0
    var completedAt: Date?
    var skippedOn: String?
    var completionDetails: CompletionDetails? = nil
    // A compact state marker keeps completed tasks closed after their logs are erased.
    var completionCleared: Bool? = nil
    var isComplete: Bool { completedAt != nil || completionCleared == true }
}
enum AppTheme: String, Codable, CaseIterable {
    case system, light, dark
    var title: String { switch self { case .system: return L("跟随系统"); case .light: return L("浅色"); case .dark: return L("深色") } }
}
struct Preferences: Codable, Equatable {
    var pinned = false
    var menuList = false // Legacy preference; ordinary clicks now always open the panel.
    var theme: AppTheme = .system
    var language: AppLanguage = .system
    var dayStartHour = 0
    var workday = WorkdaySettings()
    init() {}
    enum CodingKeys: String, CodingKey { case pinned, menuList, theme, language, dayStartHour, workday }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        menuList = try c.decodeIfPresent(Bool.self, forKey: .menuList) ?? false
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        dayStartHour = try c.decodeIfPresent(Int.self, forKey: .dayStartHour) ?? 0
        workday = try c.decodeIfPresent(WorkdaySettings.self, forKey: .workday) ?? WorkdaySettings()
    }
}
struct Database: Codable, Equatable {
    var version = 1
    var plans: [Plan] = []
    var entries: [String: Entry] = [:]
    var preferences = Preferences()
    var workdayCache: [String: WorkdayDecision]? = nil
    mutating func restoreLegacyPausedPlans() {
        for i in plans.indices { plans[i].archived = false }
    }
    func validate() throws {
        guard version == 1 else { throw DataIssue.invalid("不支持此数据版本。") }
        guard (0...6).contains(preferences.dayStartHour) else { throw DataIssue.invalid("每日切换时间应为 00:00 至 06:00。") }
        guard Set(plans.map(\.id)).count == plans.count,
              plans.allSatisfy({ $0.validationKey == nil }),
              entries.values.allSatisfy({ $0.progress >= 0 }) else { throw DataIssue.invalid("数据格式无效。") }
    }
}
enum DataIssue: LocalizedError {
    case invalid(String)
    case operation(String, Error)
    var errorDescription: String? {
        switch self {
        case .invalid(let key): return L(key)
        case .operation(let key, let cause): return L(key, Localization.errorDescription(cause))
        }
    }
}
struct Occurrence: Identifiable {
    let plan: Plan
    let date: Date
    let entry: Entry
    let id: String
    var isComplete: Bool { entry.isComplete }
}

struct Planner {
    var calendar: Calendar
    var dayStartHour = 0
    var workday: WorkdayPayload?
    init(calendar: Calendar = .current, dayStartHour: Int = 0, workday: WorkdayPayload? = nil) { self.calendar = calendar; self.dayStartHour = dayStartHour; self.workday = workday }
    func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }
    func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    func id(_ plan: Plan, _ date: Date) -> String { plan.id.uuidString + "/" + (plan.kind == .todo ? "once" : key(date)) }
    func dueDate(_ plan: Plan, index: Int) -> Date? {
        let anchor = day(plan.start)
        if index == 0 { return anchor }
        guard plan.rhythm != .once else { return nil }
        let value = index * plan.interval
        switch plan.rhythm {
        case .daily: return calendar.date(byAdding: .day, value: value, to: anchor)
        case .weekly: return calendar.date(byAdding: .day, value: value * 7, to: anchor)
        case .monthly, .yearly:
            // Always calculate from the original month/day; Jan 31 → Feb 28 → Mar 31.
            let anchorDay = calendar.component(.day, from: anchor)
            let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: anchor))!
            let component: Calendar.Component = plan.rhythm == .monthly ? .month : .year
            guard let base = calendar.date(byAdding: component, value: value, to: monthStart),
                  let range = calendar.range(of: .day, in: .month, for: base) else { return nil }
            return calendar.date(byAdding: .day, value: min(anchorDay, range.count) - 1, to: base)
        case .once: return nil
        }
    }
    func fixedIsScheduled(_ plan: Plan, on date: Date) -> Bool {
        guard day(date) >= day(plan.start), day(date) >= planningDay(plan.created) else { return false }
        switch plan.rhythm {
        case .daily: return true
        case .weekly: return plan.weeklyMode == nil ? plan.weekdays.contains(calendar.component(.weekday, from: date)) : customWeekScheduled(plan, on: date)
        case .monthly: return plan.monthDays.contains(calendar.component(.day, from: date))
        default: return false
        }
    }
    func occurrences(_ db: Database, on now: Date) -> [Occurrence] {
        let today = planningDay(now)
        var result: [Occurrence] = []
        for plan in db.plans where !plan.archived {
            func append(_ date: Date) {
                let identifier = id(plan, date)
                result.append(Occurrence(plan: plan, date: date, entry: db.entries[identifier] ?? Entry(), id: identifier))
            }
            if plan.kind == .todo {
                guard today >= planningDay(plan.created) else { continue }
                let date = plan.due.map(day) ?? planningDay(plan.created)
                let entry = db.entries[id(plan, date)] ?? Entry()
                if !entry.isComplete || entry.completedAt.map({ planningDay($0) == today }) == true { append(date) }
            } else if plan.kind == .fixed {
                if fixedIsScheduled(plan, on: today) { append(today) }
            } else {
                // Include every outstanding past cycle and the current cycle, including future due dates.
                // Binary search avoids scanning decades of daily recurrences on each refresh.
                guard today >= planningDay(plan.created) else { continue }
                var lo = 0, hi = 1
                if plan.rhythm != .once {
                    while let d = dueDate(plan, index: hi), d < today, hi < 1_048_576 { hi *= 2 }
                    while lo < hi {
                        let mid = (lo + hi) / 2
                        if let d = dueDate(plan, index: mid), d < today { lo = mid + 1 } else { hi = mid }
                    }
                }
                for index in 0...lo {
                    guard let d = dueDate(plan, index: index) else { continue }
                    let e = db.entries[id(plan, d)] ?? Entry()
                    if !e.isComplete || e.completedAt.map({ planningDay($0) == today }) == true { append(d) }
                }
                // Early completion must not bring the next cycle forward before its window starts.
            }
        }
        return result.sorted {
            let leftRank = $0.isComplete ? 2 : isSkipped($0, on: now) ? 1 : 0
            let rightRank = $1.isComplete ? 2 : isSkipped($1, on: now) ? 1 : 0
            if leftRank != rightRank { return leftRank < rightRank }
            let leftPriority = $0.plan.kind == .todo ? 3 : $0.plan.kind == .deadline ? ($0.date <= today ? 0 : $0.plan.rhythm == .once ? 2 : 4) : 1
            let rightPriority = $1.plan.kind == .todo ? 3 : $1.plan.kind == .deadline ? ($1.date <= today ? 0 : $1.plan.rhythm == .once ? 2 : 4) : 1
            if leftPriority != rightPriority { return leftPriority < rightPriority }
            if $0.date != $1.date { return $0.date < $1.date }
            let comparison = $0.plan.title.localizedStandardCompare($1.plan.title)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return $0.id < $1.id
        }
    }
    func isSkipped(_ occurrence: Occurrence, on date: Date) -> Bool { occurrence.entry.skippedOn == planningKey(date) }
}

final class DiskStore {
    let url: URL
    init(url: URL) { self.url = url }
    func load() throws -> Database {
        guard FileManager.default.fileExists(atPath: url.path) else { return Database() }
        var db = try JSONDecoder().decode(Database.self, from: Data(contentsOf: url))
        try db.validate()
        db.restoreLegacyPausedPlans()
        return db
    }
    func save(_ db: Database) throws {
        try db.validate()
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(db)
        if FileManager.default.fileExists(atPath: url.path) {
            let old = try Data(contentsOf: url)
            // Only a validated previous database can replace the recovery copy.
            let previous = try JSONDecoder().decode(Database.self, from: old)
            try previous.validate()
            try old.write(to: url.appendingPathExtension("backup"), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.appendingPathExtension("backup").path)
        }
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
