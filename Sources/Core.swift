import Foundation

enum PlanKind: String, Codable, CaseIterable { case fixed, deadline, todo
    var title: String { switch self { case .fixed: return L(.taskKindFixed); case .deadline: return L(.taskKindDeadline); case .todo: return L(.taskKindTodo) } }
}
enum TodoPriority: String, Codable, CaseIterable {
    case p0 = "P0", p1 = "P1", p2 = "P2"
}
enum Rhythm: String, Codable, CaseIterable { case daily, weekly, monthly, yearly, once
    var title: String {
        switch self { case .daily: return L(.rhythmDaily); case .weekly: return L(.rhythmWeekly); case .monthly: return L(.rhythmMonthly); case .yearly: return L(.rhythmYearly); case .once: return L(.rhythmOnce) }
    }
    func intervalUnit(_ count: Int) -> String {
        switch self {
        case .daily: return L(count == 1 ? .unitDay : .unitDays)
        case .weekly: return L(count == 1 ? .unitWeek : .unitWeeks)
        case .monthly: return L(count == 1 ? .unitMonth : .unitMonths)
        case .yearly: return L(count == 1 ? .unitYear : .unitYears)
        case .once: return L(count == 1 ? .unitTime : .unitTimes)
        }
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
    var todoPriority: TodoPriority? = nil
    var effectiveTodoPriority: TodoPriority {
        get { todoPriority ?? .p2 }
        set { todoPriority = newValue == .p2 ? nil : newValue }
    }
    var ruleText: String {
        if kind == .todo { return due == nil ? L(.taskTodoUndated) : L(.taskTodoDated) }
        if kind == .fixed {
            switch rhythm {
            case .weekly:
                if let weeklyMode { return weeklyMode.isAB ? L(.weeklyAbDescription) : weeklyMode.title }
                let names = [1: L(.weekdaySunday), 2: L(.weekdayMonday), 3: L(.weekdayTuesday), 4: L(.weekdayWednesday), 5: L(.weekdayThursday), 6: L(.weekdayFriday), 7: L(.weekdaySaturday)]
                return L(.scheduleWeeklyDays, weekdays.sorted().map { names[$0] ?? "" }.joined(separator: L(.formatListSeparator)))
            case .monthly: return L(.scheduleMonthlyDays, monthDays.sorted().map(String.init).joined(separator: L(.formatListSeparator)))
            default: return L(.rhythmDaily)
            }
        }
        if rhythm == .once { return L(.scheduleOnce) }
        return L(.scheduleDueEvery, interval, rhythm.intervalUnit(interval))
    }
    var validationError: String? { validationKey.map { L($0) } }
    var validationKey: L10nKey? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .validationTitleRequired }
        if title.count > 120 { return .validationTitleLength }
        if !(1...999).contains(target) { return .validationTargetRange }
        if !(1...365).contains(interval) { return .validationIntervalRange }
        if kind == .todo && rhythm != .once { return .validationTodoRepeat }
        if kind == .fixed {
            if ![Rhythm.daily, .weekly, .monthly].contains(rhythm) { return .validationRoutineRhythm }
            if rhythm == .weekly && weeklyMode == nil && (weekdays.isEmpty || weekdays.contains(where: { !(1...7).contains($0) })) { return .validationWeekdays }
            if rhythm == .monthly && (monthDays.isEmpty || monthDays.contains(where: { !(1...31).contains($0) })) { return .validationMonthDays }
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
    var title: String { switch self { case .system: return L(.appearanceSystem); case .light: return L(.appearanceLight); case .dark: return L(.appearanceDark) } }
}
struct Preferences: Codable, Equatable {
    var pinned = false
    var showPanelSummary = true
    var panelNoteKinds = PlanKind.allCases
    var menuList = false // Legacy preference; ordinary clicks now always open the panel.
    var theme: AppTheme = .system
    var language: AppLanguage = .system
    var dayStartHour = 0
    var workday = WorkdaySettings()
    init() {}
    enum CodingKeys: String, CodingKey { case pinned, showPanelSummary, panelNoteKinds, menuList, theme, language, dayStartHour, workday }
    private enum LegacyCodingKeys: String, CodingKey { case showPanelNotes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        showPanelSummary = try c.decodeIfPresent(Bool.self, forKey: .showPanelSummary) ?? true
        if let kinds = try c.decodeIfPresent([PlanKind].self, forKey: .panelNoteKinds) {
            panelNoteKinds = PlanKind.allCases.filter(kinds.contains)
        } else {
            let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
            if try legacy.decodeIfPresent(Bool.self, forKey: .showPanelNotes) == false { panelNoteKinds = [] }
        }
        menuList = try c.decodeIfPresent(Bool.self, forKey: .menuList) ?? false
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        dayStartHour = try c.decodeIfPresent(Int.self, forKey: .dayStartHour) ?? 0
        workday = try c.decodeIfPresent(WorkdaySettings.self, forKey: .workday) ?? WorkdaySettings()
    }

    mutating func setPanelNotes(_ visible: Bool, for kind: PlanKind) {
        panelNoteKinds = PlanKind.allCases.filter { $0 == kind ? visible : panelNoteKinds.contains($0) }
    }
}

enum PanelEncouragement {
    private static let messages: [L10nKey] = [
        .panelEncouragement01, .panelEncouragement02, .panelEncouragement03, .panelEncouragement04, .panelEncouragement05,
        .panelEncouragement06, .panelEncouragement07, .panelEncouragement08, .panelEncouragement09, .panelEncouragement10
    ]

    static func key(for planDate: Date, calendar: Calendar) -> L10nKey {
        let day = (calendar.ordinality(of: .day, in: .era, for: planDate) ?? 1) - 1
        let cycle = day / messages.count
        var order = shuffled(cycle)
        // Swapping the first two leaves the last sentence available for the next boundary check.
        if order.first == shuffled(cycle - 1).last { order.swapAt(0, 1) }
        return order[day % messages.count]
    }

    private static func shuffled(_ cycle: Int) -> [L10nKey] {
        var order = messages
        var seed = UInt64(truncatingIfNeeded: cycle)
        // A stable seed keeps the same sentence on every refresh and after a restart.
        for index in order.indices.dropFirst().reversed() {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            order.swapAt(index, Int((seed >> 32) % UInt64(index + 1)))
        }
        return order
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
        guard version == 1 else { throw DataIssue.invalid(.errorDatabaseVersion) }
        guard (0...6).contains(preferences.dayStartHour) else { throw DataIssue.invalid(.errorRolloverHour) }
        guard Set(plans.map(\.id)).count == plans.count,
              plans.allSatisfy({ $0.validationKey == nil }),
              entries.values.allSatisfy({ $0.progress >= 0 }) else { throw DataIssue.invalid(.errorDatabaseInvalid) }
    }
}
enum DataIssue: LocalizedError {
    case invalid(L10nKey)
    case operation(L10nKey, Error)
    case shellExit(Int32, String)
    case shellSignal(Int32, String)
    var errorDescription: String? {
        switch self {
        case .invalid(let key): return L(key)
        case .operation(let key, let cause): return L(key, Localization.errorDescription(cause))
        case .shellExit(let code, let details):
            return details.isEmpty ? L(.errorShellExitCode, code) : L(.errorShellExitDetails, code, details)
        case .shellSignal(let signal, let details):
            return details.isEmpty ? L(.errorShellSignal, signal) : L(.errorShellSignalDetails, signal, details)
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
            let leftCategory = $0.plan.kind == .todo ? 3 : $0.plan.kind == .deadline ? ($0.date <= today ? 0 : $0.plan.rhythm == .once ? 2 : 4) : 1
            let rightCategory = $1.plan.kind == .todo ? 3 : $1.plan.kind == .deadline ? ($1.date <= today ? 0 : $1.plan.rhythm == .once ? 2 : 4) : 1
            if leftCategory != rightCategory { return leftCategory < rightCategory }
            if $0.plan.kind == .todo && $0.plan.effectiveTodoPriority != $1.plan.effectiveTodoPriority {
                return $0.plan.effectiveTodoPriority.rawValue < $1.plan.effectiveTodoPriority.rawValue
            }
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
