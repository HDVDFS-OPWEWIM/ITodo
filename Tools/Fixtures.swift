import Foundation

@main struct Fixtures {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let english = CommandLine.arguments.contains("--english")
        func sample(_ chinese: String, _ translation: String) -> String { english ? translation : chinese }
        let planner = Planner()
        let today = planner.day(Date())
        let earlier = planner.calendar.date(byAdding: .day, value: -10, to: today)!
        let water = Plan(title: sample("喝 3 杯水", "Practice Swift for 25 minutes"), note: sample("上午、午后、晚饭后，给自己补充一点水分。", "One focused session toward a bigger learning goal."), start: earlier, target: english ? 1 : 3, unit: sample("杯", "times"), created: earlier)
        let words = Plan(title: sample("学习 15 个单词", "Learn 15 words"), note: sample("复习旧词，再认识几个新朋友。", "Review yesterday's words, then learn something new."), rhythm: .weekly, weekdays: [planner.calendar.component(.weekday, from: today)], start: earlier, created: earlier)
        let social = Plan(title: sample("参加社交组织", "Attend a community event"), rhythm: .monthly, monthDays: [1, 10, 12], start: earlier, created: earlier)
        let read = Plan(title: sample("读书 20 分钟", "Read for 20 minutes"), start: earlier, created: earlier)
        let rent = Plan(title: sample("交房租", "Pay rent"), note: sample("每个月 15 日前完成转账。", "Keep recurring commitments separate from daily practice."), kind: .deadline, rhythm: .monthly, start: planner.calendar.date(byAdding: .day, value: 11, to: today)!, created: earlier)
        let electricity = Plan(title: sample("交电费", "Pay electricity bill"), kind: .deadline, rhythm: .monthly, start: planner.calendar.date(byAdding: .day, value: -1, to: today)!, created: earlier)
        let walk = Plan(title: sample("出门散步", "Go for a walk"), start: earlier, created: earlier)
        let todo = Plan(title: sample("整理书架", "Organize the bookshelf"), note: sample("有空时完成，不设截止日期。", "A small task for when there is room. No due date."), kind: .todo, rhythm: .once, created: earlier)
        let datedTodo = Plan(title: sample("领取快递", "Pick up a parcel"), kind: .todo, rhythm: .once, created: earlier, due: planner.calendar.date(byAdding: .day, value: 2, to: today)!)
        var db = Database(plans: [water, words, social, read, rent, electricity, walk, todo, datedTodo])
        db.entries[planner.id(water, today)] = Entry(progress: english ? 0 : 1)
        db.entries[planner.id(read, today)] = Entry(progress: 1, completedAt: today.addingTimeInterval(9 * 3600))
        db.entries[planner.id(walk, today)] = Entry(skippedOn: planner.key(today))
        for offset in 1...6 {
            let d = planner.calendar.date(byAdding: .day, value: -offset, to: today)!
            for plan in offset % 2 == 0 ? [water, read] : [read] {
                db.entries[planner.id(plan, d)] = Entry(progress: plan.target, completedAt: d.addingTimeInterval(10 * 3600))
            }
        }
        try DiskStore(url: root.appendingPathComponent("plans.json")).save(db)
    }
}
