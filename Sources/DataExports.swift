import Foundation

/// Transferable plan definitions, deliberately separate from the local database.
struct PlanConfiguration: Codable {
    var format = "iplan-configuration"
    var version = 2
    var plans: [Plan]
    func validate() throws {
        guard format == "iplan-configuration", [1, 2].contains(version) else { throw DataIssue.invalid(.errorConfigurationVersion) }
        try Database(plans: plans).validate()
    }
    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
    static func decode(_ data: Data) throws -> PlanConfiguration {
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let result: PlanConfiguration
        if object?["format"] != nil {
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            result = try decoder.decode(PlanConfiguration.self, from: data)
        } else {
            // Previous versions exported the entire database. Read only its definitions.
            struct Legacy: Decodable { let version: Int; let plans: [Plan] }
            let legacy = try JSONDecoder().decode(Legacy.self, from: data)
            guard legacy.version == 1 else { throw DataIssue.invalid(.errorConfigurationVersion) }
            result = PlanConfiguration(plans: legacy.plans)
        }
        try result.validate()
        return result
    }
}

struct CompletionDetails: Codable, Equatable {
    var planID: UUID
    var title: String
    var note: String
    var kind: PlanKind
    var scheduledDate: String?
    init(plan: Plan, key: String) {
        planID = plan.id; title = plan.title; note = plan.note; kind = plan.kind
        scheduledDate = key.hasSuffix("/once") ? plan.due.map { Planner().key($0) } : String(key.suffix(10))
    }
}

enum CompletionPeriod: String, CaseIterable {
    case thisMonth, lastMonth, thisQuarter, lastQuarter, thisHalfYear, thisYear
    var title: String {
        switch self {
        case .thisMonth: return L(.reportThisMonth)
        case .lastMonth: return L(.reportLastMonth)
        case .thisQuarter: return L(.reportThisQuarter)
        case .lastQuarter: return L(.reportLastQuarter)
        case .thisHalfYear: return L(.reportThisHalfYear)
        case .thisYear: return L(.reportThisYear)
        }
    }
    func interval(now: Date, calendar: Calendar) -> DateInterval {
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let yearStart = calendar.date(from: calendar.dateComponents([.year], from: now))!
        let month = calendar.component(.month, from: now)
        let quarterStart = calendar.date(byAdding: .month, value: ((month - 1) / 3) * 3, to: yearStart)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        switch self {
        case .thisMonth: return DateInterval(start: monthStart, end: tomorrow)
        case .lastMonth: return DateInterval(start: calendar.date(byAdding: .month, value: -1, to: monthStart)!, end: monthStart)
        case .thisQuarter: return DateInterval(start: quarterStart, end: tomorrow)
        case .lastQuarter: return DateInterval(start: calendar.date(byAdding: .month, value: -3, to: quarterStart)!, end: quarterStart)
        case .thisHalfYear: return DateInterval(start: calendar.date(byAdding: .month, value: month <= 6 ? 0 : 6, to: yearStart)!, end: tomorrow)
        case .thisYear: return DateInterval(start: yearStart, end: tomorrow)
        }
    }
}
struct CompletionReport: Codable {
    struct Record: Codable {
        var recordID: String
        var task: CompletionDetails?
        var completedAt: Date
    }
    struct TaskTotal: Codable {
        var planID: UUID?
        var title: String
        var completedCount: Int
    }
    struct Summary: Codable {
        var completedCount: Int
        var activeDays: Int
        var byType: [String: Int]
        var byDay: [String: Int]
        var byTask: [TaskTotal]
    }
    var format = "iplan-completion-report"
    var version = 1
    var generatedAt: Date
    var timeZone: String
    var period: CompletionPeriod.RawValue
    var startDate: String
    var endDate: String // Inclusive local date. Records never exceed generatedAt.
    var summary: Summary
    var records: [Record]
    init(db: Database, period: CompletionPeriod, now: Date, calendar: Calendar = .current) {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        let planner = Planner(calendar: gregorian)
        let range = period.interval(now: now, calendar: gregorian)
        generatedAt = now; timeZone = gregorian.timeZone.identifier; self.period = period.rawValue
        startDate = planner.key(range.start)
        endDate = planner.key(gregorian.date(byAdding: .day, value: -1, to: range.end)!)
        records = db.entries.compactMap { key, entry in
            guard let completed = entry.completedAt, completed >= range.start, completed < range.end, completed <= now else { return nil }
            let plan = db.plans.first { key.hasPrefix($0.id.uuidString + "/") }
            return Record(recordID: key, task: entry.completionDetails ?? plan.map { CompletionDetails(plan: $0, key: key) }, completedAt: completed)
        }.sorted { $0.completedAt != $1.completedAt ? $0.completedAt < $1.completedAt : $0.recordID < $1.recordID }
        var byType = ["fixed": 0, "deadline": 0, "todo": 0], byDay: [String: Int] = [:]
        for record in records {
            byType[record.task?.kind.rawValue ?? "unknown", default: 0] += 1
            byDay[planner.key(record.completedAt), default: 0] += 1
        }
        let groups = Dictionary(grouping: records) { $0.task?.planID.uuidString ?? $0.recordID.components(separatedBy: "/")[0] }
        var byTask: [TaskTotal] = []
        for group in groups.values {
            let last = group.last!
            byTask.append(TaskTotal(planID: last.task?.planID, title: last.task?.title ?? L(.historyPastTask), completedCount: group.count))
        }
        byTask.sort { left, right in
            if left.completedCount != right.completedCount { return left.completedCount > right.completedCount }
            let leftKey = left.planID?.uuidString ?? left.title
            let rightKey = right.planID?.uuidString ?? right.title
            return leftKey < rightKey
        }
        summary = Summary(completedCount: records.count, activeDays: byDay.count, byType: byType, byDay: byDay, byTask: byTask)
    }
    func encoded() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}
