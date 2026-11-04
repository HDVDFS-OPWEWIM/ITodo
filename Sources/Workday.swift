import Foundation

enum WeeklyMode: String, Codable { case customWorkday, abWeekendOff, abSundayOff
    var isAB: Bool { self != .customWorkday }
    var title: String {
        switch self {
        case .customWorkday: return L("工作日（自定义）")
        case .abWeekendOff: return L("大小周休六日")
        case .abSundayOff: return L("大小周休日")
        }
    }
}
enum WorkdaySource: String, Codable, CaseIterable { case http, shell }
struct WorkdaySettings: Codable, Equatable {
    var revision = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    var enabled = false
    var source: WorkdaySource = .http
    var url = ""
    var method = "GET"
    var headers = "{}"
    var body = ""
    var scriptPath = ""
    var validationError: String? { validationKey.map { L($0) } }
    var validationKey: String? {
        guard enabled else { return nil }
        if source == .http {
            guard let address = URL(string: url), ["http", "https"].contains(address.scheme?.lowercased() ?? ""), address.host != nil else { return "请填写有效的 HTTP 或 HTTPS 地址。" }
            guard ["GET", "POST"].contains(method) else { return "请求方法请选择 GET 或 POST。" }
            guard let data = headers.data(using: .utf8), (try? JSONDecoder().decode([String: String].self, from: data)) != nil else { return "Headers 必须是字符串键值组成的 JSON 对象。" }
        } else if !scriptPath.hasPrefix("/") || !FileManager.default.isReadableFile(atPath: scriptPath) {
            return "请选择可读取的本地 shell 脚本文件。"
        }
        return nil
    }
}
struct WorkdayPayload: Equatable {
    var isWorkday: Bool
    var manuallyConfirmed = false
    var reason = ""
    static func decode(_ data: Data, date: String) throws -> Self {
        struct Response: Decodable { var date: String?; var isWorkday: Bool; var reason: String? }
        guard data.count <= 65_536, let value = try? JSONDecoder().decode(Response.self, from: data) else {
            throw DataIssue.invalid("响应必须是包含布尔值 isWorkday 的 JSON，且不超过 64 KB。")
        }
        guard value.date == nil || value.date == date else { throw DataIssue.invalid("响应日期与请求的计划日不一致。") }
        return Self(isWorkday: value.isWorkday, reason: String((value.reason ?? "").prefix(200)))
    }
}
struct WorkdayDecision: Codable, Equatable {
    var date: String
    var isWorkday: Bool
    var reason: String
    var manual: Bool
    var fetchedAt: Date
    var payload: WorkdayPayload { WorkdayPayload(isWorkday: isWorkday, manuallyConfirmed: manual, reason: reason) }
}
enum WorkdaySyncState: Equatable { case idle, syncing(Int), ready, needsConfirmation }

extension Planner {
    func planningDay(_ instant: Date) -> Date {
        let civil = day(instant)
        let boundary = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: civil, matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)!
        return instant < boundary ? calendar.date(byAdding: .day, value: -1, to: civil)! : civil
    }
    func planningKey(_ instant: Date) -> String { key(planningDay(instant)) }
    func nextBoundary(after instant: Date) -> Date {
        calendar.nextDate(after: instant, matching: DateComponents(hour: dayStartHour, minute: 0, second: 0), matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)!
    }
    func monday(of date: Date) -> Date {
        let weekday = calendar.component(.weekday, from: date)
        return calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day(date))!
    }
    func abSaturdayWorks(_ plan: Plan, on date: Date) -> Bool {
        let parts = plan.weekAnchor?.split(separator: "-").compactMap { Int($0) } ?? []
        let reference = parts.count == 3 ? calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
        let anchor = monday(of: reference ?? plan.start)
        let distance = calendar.dateComponents([.day], from: anchor, to: monday(of: date)).day! / 7
        let samePhase = abs(distance % 2) == 0
        return samePhase ? plan.weeklyMode == .abSundayOff : plan.weeklyMode == .abWeekendOff
    }
    func customWeekScheduled(_ plan: Plan, on date: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        let payload = workday ?? WorkdayPayload(isWorkday: (2...6).contains(weekday))
        if payload.manuallyConfirmed { return payload.isWorkday }
        if plan.weeklyMode == .customWorkday { return payload.isWorkday }
        if weekday == 7 { return abSaturdayWorks(plan, on: date) }
        if weekday == 1 { return false }
        return payload.isWorkday
    }
}
