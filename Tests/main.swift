import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
let planner = Planner(calendar: calendar)
func date(_ s: String) -> Date {
    let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: s.count == 10 ? s + " 12:00" : s)!
}
var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { fputs("FAIL: \(message)\n", stderr); exit(1) }
}
func fixed(_ rhythm: Rhythm = .daily) -> Plan {
    Plan(title: "学习单词", kind: .fixed, rhythm: rhythm, start: date("2026-11-01"), created: date("2026-11-01"))
}
func deadline(_ rhythm: Rhythm = .monthly, _ start: String = "2026-11-15") -> Plan {
    Plan(title: "交房租", kind: .deadline, rhythm: rhythm, start: date(start), created: date("2026-11-01"))
}
var p = fixed(.weekly); p.weekdays = [3, 5]
check(planner.fixedIsScheduled(p, on: date("2026-11-03")), "Tuesday appears")
check(planner.fixedIsScheduled(p, on: date("2026-11-05")), "Thursday appears")
check(!planner.fixedIsScheduled(p, on: date("2026-11-04")), "Wednesday absent")
p = fixed(.monthly); p.monthDays = [1, 10, 12, 31]
for d in ["2026-11-01", "2026-11-10", "2026-11-12", "2026-12-31"] { check(planner.fixedIsScheduled(p, on: date(d)), "monthly \(d)") }
check(!planner.fixedIsScheduled(p, on: date("2026-11-30")), "missing 31 skipped")
p = fixed(); p.target = 3
var db = Database(plans: [p])
let today = date("2026-11-04")
check(planner.occurrences(db, on: today).count == 1, "daily one occurrence")
db.entries[planner.id(p, today)] = Entry(progress: 3, completedAt: today)
check(planner.occurrences(db, on: today)[0].isComplete, "today complete")
check(!planner.occurrences(db, on: date("2026-11-05"))[0].isComplete, "tomorrow resets")
check(planner.occurrences(Database(plans: [p]), on: date("2026-11-10")).count == 1, "fixed no backlog")
db.entries[planner.id(p, today)] = Entry(skippedOn: planner.key(today))
check(planner.isSkipped(planner.occurrences(db, on: today)[0], on: today), "skip today")
check(!planner.isSkipped(planner.occurrences(db, on: date("2026-11-05"))[0], on: date("2026-11-05")), "fixed next day restored")
p = deadline(); db = Database(plans: [p])
check(planner.key(planner.occurrences(db, on: today)[0].date) == "2026-11-15", "future due available")
db.entries[planner.id(p, date("2026-11-15"))] = Entry(progress: 1, completedAt: today)
check(planner.occurrences(db, on: today).count == 1, "early completed stays today")
check(planner.occurrences(db, on: date("2026-11-05")).isEmpty, "next cycle not premature")
check(planner.occurrences(db, on: date("2026-11-16")).count == 1, "next cycle after previous due")
check(planner.key(planner.occurrences(db, on: date("2026-11-16"))[0].date) == "2026-12-15", "next due correct")
db = Database(plans: [p])
check(planner.occurrences(db, on: date("2027-01-16")).count == 4, "each overdue cycle retained")
db.entries[planner.id(p, date("2026-11-15"))] = Entry(skippedOn: "2026-11-16")
check(!planner.isSkipped(planner.occurrences(db, on: date("2026-11-17"))[0], on: date("2026-11-17")), "deadline skip only today")
p = deadline(.once)
check(planner.occurrences(Database(plans: [p]), on: date("2027-01-16")).count == 1, "one-time overdue retained")
db = Database(plans: [p]); db.entries[planner.id(p, p.start)] = Entry(progress: 1, completedAt: date("2026-11-15"))
check(planner.occurrences(db, on: date("2026-11-16")).isEmpty, "one-time completion no repeat")
p = deadline(.monthly, "2027-01-31")
check(planner.key(planner.dueDate(p, index: 1)!) == "2027-02-28", "month end clamps")
check(planner.key(planner.dueDate(p, index: 2)!) == "2027-03-31", "anchor preserved")
p = deadline(.yearly, "2024-02-29")
check(planner.key(planner.dueDate(p, index: 1)!) == "2025-02-28", "leap year clamps")
check(planner.key(planner.dueDate(p, index: 4)!) == "2028-02-29", "leap anchor preserved")
p = deadline(.weekly); p.interval = 2
check(planner.key(planner.dueDate(p, index: 1)!) == "2026-11-29", "two weeks")
p = fixed(); p.start = date("2026-12-01")
check(planner.occurrences(Database(plans: [p]), on: today).isEmpty, "future start excluded")
p = fixed(); p.archived = true
check(planner.occurrences(Database(plans: [p]), on: today).isEmpty, "paused excluded")
p = fixed(); p.title = "  "
check(p.validationError != nil, "blank title rejected")
p = fixed(.weekly); p.weekdays = []
check(p.validationError != nil, "empty weekdays rejected")
p = fixed(.monthly); p.monthDays = [32]
check(p.validationError != nil, "invalid day rejected")
var ny = Calendar(identifier: .gregorian); ny.timeZone = TimeZone(identifier: "America/New_York")!
let nyPlanner = Planner(calendar: ny)
var dc = DateComponents(); dc.year = 2026; dc.month = 3; dc.day = 7; dc.hour = 12
p = deadline(.daily); p.start = ny.date(from: dc)!
check(nyPlanner.key(nyPlanner.dueDate(p, index: 2)!) == "2026-03-09", "DST uses civil dates")
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IPlanTests-\(UUID())")
defer { try? FileManager.default.removeItem(at: folder) }
let disk = DiskStore(url: folder.appendingPathComponent("plans.json"))
let fresh = try disk.load(); check(fresh == Database(), "fresh db")
db = Database(plans: [fixed()]); try disk.save(db)
let restored = try disk.load(); check(restored == db, "roundtrip")
let old = db; db.preferences.pinned = true; try disk.save(db)
let backup = try JSONDecoder().decode(Database.self, from: Data(contentsOf: disk.url.appendingPathExtension("backup")))
check(backup == old, "previous validated backup")
try Data("bad-json".utf8).write(to: disk.url)
do { _ = try disk.load(); check(false, "corrupt should fail") } catch { check(true, "corrupt read protected") }
do { try disk.save(db); check(false, "corrupt should not overwrite") } catch { check(true, "corrupt write protected") }
let raw = try String(contentsOf: disk.url, encoding: .utf8); check(raw == "bad-json", "bad file untouched")
var invalid = Database(); invalid.version = 99
do { try invalid.validate(); check(false, "unknown version") } catch { check(true, "unknown version rejected") }
// Urgency ranks apply within pending status; handled items never jump ahead.
let blue = fixed()
let overdueTask = deadline(.once, "2026-11-02")
let dueToday = deadline(.once, "2026-11-04")
let future = deadline(.once, "2026-11-15")
var ordered = Database(plans: [blue, future, dueToday, overdueTask])
func sortedIDs() -> [UUID] { planner.occurrences(ordered, on: today).map { $0.plan.id } }
check(sortedIDs() == [overdueTask.id, dueToday.id, blue.id, future.id], "overdue and due today before blue then future")
ordered.entries[planner.id(overdueTask, overdueTask.start)] = Entry(progress: 1, completedAt: today)
check(sortedIDs() == [dueToday.id, blue.id, future.id, overdueTask.id], "completed urgent task moves below all pending")
ordered.entries[planner.id(dueToday, dueToday.start)] = Entry(skippedOn: planner.key(today))
check(sortedIDs() == [blue.id, future.id, dueToday.id, overdueTask.id], "skipped urgent task moves below all pending")
ordered.entries.removeValue(forKey: planner.id(dueToday, dueToday.start))
check(sortedIDs().first == dueToday.id, "restoring urgent task restores top rank")
ordered.entries.removeValue(forKey: planner.id(overdueTask, overdueTask.start))
check(sortedIDs().first == overdueTask.id, "undo complete restores overdue rank")
ordered.entries[planner.id(blue, today)] = Entry(progress: 1, completedAt: today)
check(sortedIDs().last == blue.id, "completed blue follows future red pending")
let duplicate = blue
var sameTitle = blue; sameTitle.id = UUID()
ordered = Database(plans: [duplicate, sameTitle])
let stableOrder = sortedIDs(); ordered.plans.reverse()
check(sortedIDs() == stableOrder, "equal title tie break stable regardless of storage order")
let undated = Plan(title: "买一本书", kind: .todo, rhythm: .once, created: date("2026-10-01"))
var topTodo = undated; topTodo.id = UUID(); topTodo.title = "Z todo"; topTodo.effectiveTodoPriority = .p0
var mediumTodo = undated; mediumTodo.id = UUID(); mediumTodo.title = "M todo"; mediumTodo.effectiveTodoPriority = .p1
var samePriority = undated; samePriority.id = UUID(); samePriority.title = "A todo"; samePriority.effectiveTodoPriority = .p1
ordered = Database(plans: [future, blue, mediumTodo, dueToday, undated, topTodo, samePriority])
check(sortedIDs() == [dueToday.id, blue.id, future.id, topTodo.id, samePriority.id, mediumTodo.id, undated.id],
      "todo priority preserves task categories and alphabetical order within a priority")
ordered.entries[planner.id(topTodo, today)] = Entry(skippedOn: planner.key(today))
check(sortedIDs().last == topTodo.id, "a skipped P0 todo stays below pending items")
ordered.entries[planner.id(topTodo, today)] = Entry(progress: 1, completedAt: today)
check(sortedIDs().last == topTodo.id, "a completed P0 todo stays below pending items")
let transportedPriority = try PlanConfiguration.decode(PlanConfiguration(plans: [topTodo, mediumTodo, undated]).encoded())
check(transportedPriority.plans.map(\.effectiveTodoPriority) == [.p0, .p1, .p2], "plan configuration preserves todo priority")
check(undated.effectiveTodoPriority == .p2, "new todos default to P2")
var legacyTodoJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(undated)) as! [String: Any]
legacyTodoJSON["priority"] = "P0"
let legacyTodo = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: legacyTodoJSON))
check(legacyTodo == undated && legacyTodo.effectiveTodoPriority == .p2, "previous priority key cannot affect todo defaults")
var todoDB = Database(plans: [undated])
let originalTodoID = planner.occurrences(todoDB, on: today)[0].id
check(planner.occurrences(todoDB, on: date("2030-12-31")).count == 1, "undated todo never expires or duplicates")
check(planner.occurrences(todoDB, on: date("2026-11-05"))[0].id == originalTodoID, "todo occurrence stable across midnight")
todoDB.entries[originalTodoID] = Entry(skippedOn: planner.key(today))
check(planner.isSkipped(planner.occurrences(todoDB, on: today)[0], on: today), "todo can be skipped today")
check(!planner.isSkipped(planner.occurrences(todoDB, on: date("2026-11-05"))[0], on: date("2026-11-05")), "skipped todo returns tomorrow")
var dated = undated; dated.due = date("2026-11-02")
check(planner.id(dated, dated.due!) == originalTodoID, "due edits never change todo record identity")
let mixed = planner.occurrences(Database(plans: [dated, blue, future, overdueTask, dueToday]), on: today)
check(mixed.map { $0.plan.id } == [overdueTask.id, dueToday.id, blue.id, future.id, dated.id], "yellow todo remains below both red and blue pending")
todoDB.entries[originalTodoID] = Entry(progress: 1, completedAt: today)
check(planner.occurrences(todoDB, on: today)[0].isComplete, "completed todo shown today")
check(planner.occurrences(todoDB, on: date("2026-11-05")).isEmpty, "completed todo does not repeat")
let legacyPlanData = try JSONEncoder().encode(fixed())
var legacyObject = try JSONSerialization.jsonObject(with: legacyPlanData) as! [String: Any]
legacyObject.removeValue(forKey: "due")
let legacyPlan = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: legacyObject))
check(legacyPlan.kind == .fixed && legacyPlan.due == nil, "old plans without optional deadline decode")
legacyObject["priority"] = "P0"
let formerPriorityRoutine = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: legacyObject))
check(formerPriorityRoutine == legacyPlan && formerPriorityRoutine.todoPriority == nil, "old routine priorities are ignored")
let todoRoundTrip = try JSONDecoder().decode(Database.self, from: JSONEncoder().encode(todoDB))
check(todoRoundTrip == todoDB, "JSON export/import preserves todo state")
let nextMonth = deadline(.monthly, "2026-11-15")
let nextYear = deadline(.yearly, "2027-01-01")
let recurringDue = deadline(.monthly, "2026-11-04")
let cycleOrder = planner.occurrences(Database(plans: [nextYear, nextMonth, dated, blue, recurringDue]), on: today)
check(cycleOrder.map { $0.plan.id } == [recurringDue.id, blue.id, dated.id, nextMonth.id, nextYear.id], "future monthly and yearly tasks follow yellow while due-today stays first")
var cycleHandled = Database(plans: [nextYear, dated])
cycleHandled.entries[planner.id(dated, today)] = Entry(progress: 1, completedAt: today)
check(planner.occurrences(cycleHandled, on: today).map { $0.plan.id } == [nextYear.id, dated.id], "future cycles still precede completed tasks")
Localization.language = .en
check(PlanKind.todo.title == "General task" && AppTheme.dark.title == "Dark", "English task names and settings")
check(L(.plansDeleteTitle, 3) == "Delete 3 plans?", "localized messages interpolate values")
check(Plan(title: "test", rhythm: .weekly).ruleText.contains("Weekly"), "repeat descriptions translated")
Localization.language = .zh
check(PlanKind.todo.title == "普通任务", "Chinese task naming")

// Calendar export periods are local, half-open ranges; current periods stop today.
for (period, start, end) in [(CompletionPeriod.thisMonth, "2026-11-01", "2026-11-05"), (.lastMonth, "2026-10-01", "2026-11-01"), (.thisQuarter, "2026-10-01", "2026-11-05"), (.lastQuarter, "2026-07-01", "2026-10-01"), (.thisHalfYear, "2026-07-01", "2026-11-05"), (.thisYear, "2026-01-01", "2026-11-05")] {
    let interval = period.interval(now: today, calendar: calendar)
    check(planner.key(interval.start) == start && planner.key(interval.end) == end, "calendar boundaries: \(period)")
}
let january = CompletionPeriod.lastQuarter.interval(now: date("2026-01-02"), calendar: calendar)
check(planner.key(january.start) == "2025-10-01" && planner.key(january.end) == "2026-01-01", "previous quarter crosses year")
let december = CompletionPeriod.lastMonth.interval(now: date("2026-01-01"), calendar: calendar)
check(planner.key(december.start) == "2025-12-01", "previous month crosses year")
let leap = CompletionPeriod.lastMonth.interval(now: date("2024-03-01"), calendar: calendar)
check(planner.key(leap.start) == "2024-02-01" && planner.key(leap.end) == "2024-03-01", "leap February month range")
check(planner.key(CompletionPeriod.thisHalfYear.interval(now: date("2026-06-30"), calendar: calendar).start) == "2026-01-01", "first half begins January")
check(planner.key(CompletionPeriod.thisHalfYear.interval(now: date("2026-07-01"), calendar: calendar).start) == "2026-07-01", "second half begins July")
var reportDB = Database(plans: [blue])
for (key, value) in [("a", date("2026-10-31 23:59")), ("b", date("2026-11-01 00:00")), ("c", today), ("d", today.addingTimeInterval(60)), ("e", date("2026-12-01 00:00"))] {
    reportDB.entries[blue.id.uuidString + "/" + key] = Entry(progress: 1, completedAt: value, completionDetails: CompletionDetails(plan: blue, key: planner.id(blue, today)))
}
reportDB.entries["pending"] = Entry(progress: 1)
reportDB.entries["cleared"] = Entry(completionCleared: true)
let report = CompletionReport(db: reportDB, period: .thisMonth, now: today, calendar: calendar)
check(report.records.count == 2 && report.summary.completedCount == 2, "report includes start and now, excludes previous month, future times and incomplete states")
check(report.summary.activeDays == 2 && report.summary.byType["fixed"] == 2 && report.summary.byTask[0].completedCount == 2, "report summaries agree with records")
check(report.startDate == "2026-11-01" && report.endDate == "2026-11-04" && report.timeZone == "Asia/Tokyo", "report dates are inclusive and timezone explicit")
let reportJSON = try JSONSerialization.jsonObject(with: report.encoded()) as! [String: Any]
check(reportJSON["generatedAt"] is String && reportJSON["plans"] == nil && reportJSON["preferences"] == nil, "completion export uses ISO dates without plan configuration or preferences")
let emptyReport = CompletionReport(db: Database(), period: .thisYear, now: today, calendar: calendar)
check(emptyReport.summary.completedCount == 0 && emptyReport.records.isEmpty && emptyReport.summary.activeDays == 0, "empty report has zero summaries and no records")
var firstDayCalendar = calendar
let firstDay = date("2026-01-01 00:00")
let firstDayReport = CompletionReport(db: Database(), period: .thisYear, now: firstDay, calendar: firstDayCalendar)
check(firstDayReport.startDate == firstDayReport.endDate && firstDayReport.endDate == "2026-01-01", "year-to-date on New Year's Day ends today")
let lastMonthReport = CompletionReport(db: reportDB, period: .lastMonth, now: today, calendar: calendar)
check(lastMonthReport.records.count == 1 && lastMonthReport.endDate == "2026-10-31", "previous month excludes next month's midnight")
var dstCalendar = Calendar(identifier: .gregorian); dstCalendar.timeZone = TimeZone(identifier: "America/New_York")!
let dstNow = dstCalendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12))!
let dstRange = CompletionPeriod.thisMonth.interval(now: dstNow, calendar: dstCalendar)
check(Planner(calendar: dstCalendar).key(dstRange.start) == "2026-03-01" && Planner(calendar: dstCalendar).key(dstRange.end) == "2026-03-10", "export boundaries follow civil days through DST")
let definitions = PlanConfiguration(plans: [blue, undated])
let configData = try definitions.encoded()
let configJSON = try JSONSerialization.jsonObject(with: configData) as! [String: Any]
check(Set(configJSON.keys) == Set(["format", "version", "plans"]), "configuration exports definitions only")
let decodedConfig = try PlanConfiguration.decode(configData)
check(decodedConfig.plans.map(\.id) == definitions.plans.map(\.id), "configuration roundtrip retains plan identities")
let legacyConfig = try PlanConfiguration.decode(JSONEncoder().encode(reportDB))
check(legacyConfig.plans.map(\.id) == [blue.id], "old complete backup imports only its plan definitions")
do { _ = try PlanConfiguration.decode(report.encoded()); check(false, "report must not be a configuration") } catch { check(true, "completion reports rejected as configuration") }
var wrongConfig = definitions; wrongConfig.version = 99
do { _ = try wrongConfig.encoded(); check(false, "unknown config version") } catch { check(true, "unsupported config version rejected") }
var duplicateConfig = definitions; duplicateConfig.plans = [blue, blue]
do { _ = try duplicateConfig.encoded(); check(false, "duplicate config plan") } catch { check(true, "duplicate configuration IDs rejected") }

let late = Planner(calendar: calendar, dayStartHour: 3)
check(late.planningKey(date("2026-11-05 02:59")) == "2026-11-04", "before rollover stays on previous planning date")
check(late.planningKey(date("2026-11-05 03:00")) == "2026-11-05", "rollover hour starts next planning date")
let ordinal = calendar.ordinality(of: .day, in: .era, for: today)!
let encouragementCycleStart = calendar.date(byAdding: .day, value: -((ordinal - 1) % 10), to: today)!
let encouragements = (0..<60).map { offset in
    PanelEncouragement.key(for: calendar.date(byAdding: .day, value: offset, to: encouragementCycleStart)!, calendar: calendar)
}
check(stride(from: 0, to: encouragements.count, by: 10).allSatisfy { Set(encouragements[$0..<($0 + 10)]).count == 10 },
      "each daily encouragement cycle uses all ten phrases")
check(zip(encouragements, encouragements.dropFirst()).allSatisfy { $0 != $1 }, "consecutive days never reuse the same encouragement")
check(PanelEncouragement.key(for: late.planningDay(date("2026-11-05 02:59")), calendar: calendar)
    == PanelEncouragement.key(for: late.planningDay(date("2026-11-04 12:00")), calendar: calendar), "encouragement stays the same until plan-day rollover")
check(late.nextBoundary(after: date("2026-11-05 03:00")) == date("2026-11-06 03:00"), "job schedules following boundary when current boundary reached")
let lateFixed = fixed()
var lateDB = Database(plans: [lateFixed])
lateDB.entries[late.id(lateFixed, today)] = Entry(completedAt: date("2026-11-05 01:00"))
check(late.occurrences(lateDB, on: date("2026-11-05 02:00"))[0].isComplete, "overnight completion remains in previous planning date")
check(!late.occurrences(lateDB, on: date("2026-11-05 03:00"))[0].isComplete, "daily fixed resets at configured hour")
lateDB.entries[late.id(lateFixed, today)] = Entry(skippedOn: "2026-11-04")
check(late.isSkipped(late.occurrences(lateDB, on: date("2026-11-05 02:00"))[0], on: date("2026-11-05 02:00")), "skip lasts until configured boundary")
var ab = fixed(.weekly); ab.weeklyMode = .abWeekendOff; ab.weekAnchor = "2026-11-02"
check(!planner.fixedIsScheduled(ab, on: date("2026-11-07")) && planner.fixedIsScheduled(ab, on: date("2026-11-14")), "A weekends off and B Saturday work alternate")
check(!planner.fixedIsScheduled(ab, on: date("2026-11-08")) && !planner.fixedIsScheduled(ab, on: date("2026-11-15")), "both AB phases rest Sunday")
ab.weeklyMode = .abSundayOff
check(planner.fixedIsScheduled(ab, on: date("2026-11-07")) && !planner.fixedIsScheduled(ab, on: date("2026-11-14")), "selecting B first reverses Saturday phase")
ab.weekAnchor = "2026-12-28"; ab.weeklyMode = .abWeekendOff
check(!planner.fixedIsScheduled(ab, on: date("2027-01-02")) && planner.fixedIsScheduled(ab, on: date("2027-01-09")), "AB alternation survives year boundary")
var custom = fixed(.weekly); custom.weeklyMode = .customWorkday; custom.weekdays = []
check(custom.validationError == nil, "custom workdays do not require manual weekday selection")
let holidayPlanner = Planner(calendar: calendar, workday: WorkdayPayload(isWorkday: false))
check(!holidayPlanner.fixedIsScheduled(custom, on: today) && !holidayPlanner.fixedIsScheduled(ab, on: today), "rest-day boolean suppresses custom and AB weekdays")
let makeupPlanner = Planner(calendar: calendar, workday: WorkdayPayload(isWorkday: true, manuallyConfirmed: true))
check(makeupPlanner.fixedIsScheduled(custom, on: date("2026-11-08")) && makeupPlanner.fixedIsScheduled(ab, on: date("2026-11-08")), "manual workday decision overrides Sunday")
check(planner.fixedIsScheduled(custom, on: today) && !planner.fixedIsScheduled(custom, on: date("2026-11-08")), "disabled source uses weekday fallback")
ab.weekAnchor = "2026-11-02"; ab.weeklyMode = .abWeekendOff
let ordinaryWeekend = Planner(calendar: calendar, workday: WorkdayPayload(isWorkday: false))
check(ordinaryWeekend.fixedIsScheduled(ab, on: date("2026-11-14")), "ordinary weekend result does not suppress B-week Saturday")
let manualRest = Planner(calendar: calendar, workday: WorkdayPayload(isWorkday: false, manuallyConfirmed: true))
check(!manualRest.fixedIsScheduled(ab, on: date("2026-11-14")), "manual rest-day decision overrides working AB Saturday")
check(makeupPlanner.fixedIsScheduled(ab, on: date("2026-11-07")), "manual workday decision overrides resting AB Saturday")
let legacyPrefs = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
check(legacyPrefs.dayStartHour == 0 && !legacyPrefs.workday.enabled, "old preferences retain midnight and source off")
var dstLate = Planner(calendar: ny, dayStartHour: 3)
let spring = ny.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 1, minute: 59))!
check(dstLate.planningKey(spring) == "2026-03-07" && dstLate.calendar.component(.hour, from: dstLate.nextBoundary(after: spring)) == 3, "rollover uses local DST calendar instead of fixed seconds")
let transportedAB = try PlanConfiguration.decode(PlanConfiguration(plans: [ab, custom]).encoded())
check(transportedAB.plans[0].weekAnchor == ab.weekAnchor && transportedAB.plans[1].weeklyMode == .customWorkday, "plan configuration retains AB date anchor and custom mode")

// Errors must be translated when presented, including after a language change.
let delayedIssue = DataIssue.invalid(.validationTitleRequired)
let fileIssue = DataIssue.operation(.errorExport, NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [NSLocalizedDescriptionKey: "系统语言的错误描述"]))
for language in [AppLanguage.en, .zh, .en] {
    Localization.language = language
    check(delayedIssue.errorDescription == L(.validationTitleRequired), "existing validation error follows selected language")
    check(fileIssue.errorDescription == L(.errorExport, L(.errorFileWritePermission)), "file error uses app language instead of OS description")
    check(Localization.unitTitle("times") == L(.unitTimes) && Localization.unitTitle("杯") == L(.unitCups), "built-in units translate in both directions")
    check(Localization.unitTitle("自定义单位") == "自定义单位", "custom units remain unchanged")
    check(Plan(title: "用户输入").unit == "times", "default unit has a stable stored identifier")
    check(Localization.errorDescription(DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "raw decoder detail"))) == L(.errorJsonDecode), "JSON decoder failures use app language")
    check(Localization.errorDescription(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)) == L(.errorDiskFull), "disk-full error is localized")
    check(Localization.errorDescription(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)) == L(.errorHttpRequest), "network error is localized")
    check(Localization.errorDescription(NSError(domain: "example.domain", code: 7)) == L(.errorUnknown, "example.domain", 7), "unknown failures use localized context and preserve diagnostic identity")
}
let translationURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Localization/translations.json")
let catalog = try LocalizationCatalog(data: Data(contentsOf: translationURL))
check(Set(catalog.rows.map(\.key)) == Set(L10nKey.allCases.map(\.rawValue)), "translation table and typed keys stay in sync")
check(GeneratedLocalization.en.count == L10nKey.allCases.count && GeneratedLocalization.zh.count == L10nKey.allCases.count, "both languages contain every typed key")
for row in catalog.rows {
    let key = L10nKey(rawValue: row.key)!
    check(GeneratedLocalization.en[key] == row.en && GeneratedLocalization.zh[key] == row.zh, "generated language values match table: " + row.key)
}
Localization.language = .en
check(L(.formatDateValue, "{1}", "value") == "{1}: value", "argument content is not interpreted as another placeholder")
check(Rhythm.monthly.intervalUnit(1) == "month" && Rhythm.monthly.intervalUnit(2) == "months", "singular and plural interval units come from translations")
Localization.language = .zh
print("PASS: \(checks) scheduling and persistence checks")
