import SwiftUI
import AppKit

extension PlanKind {
    var color: Color { self == .todo ? Color(red: 0.70, green: 0.48, blue: 0.04) : self == .fixed ? Color(red: 0.23, green: 0.43, blue: 0.89) : Color(red: 0.85, green: 0.28, blue: 0.34) }
    var symbol: String { self == .todo ? "checklist" : self == .fixed ? "repeat" : "calendar.badge.clock" }
}
enum Page: String, CaseIterable {
    case today, plans, stats
    var title: String {
        switch self { case .today: return L("今日计划"); case .plans: return L("全部计划"); case .stats: return L("完成记录") }
    }
}
struct EditorItem: Identifiable { var plan: Plan; var id: UUID { plan.id } }

struct RootView: View {
    @ObservedObject var store: PlanStore
    var compact = false
    var showMain: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = Page.today
    @State private var editor: EditorItem?
    @State private var statisticsPlan: Plan?
    @State private var deletionIDs: Set<UUID> = []
    @State private var selecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var search = ""
    @State private var filter: PlanKind?
    init(store: PlanStore, compact: Bool = false, initialPage: Page = .today, initialEditor: Plan? = nil, initialStatistics: Plan? = nil, initialFilter: PlanKind? = nil, initialSelecting: Bool = false, showMain: @escaping () -> Void) {
        self.store = store; self.compact = compact; self.showMain = showMain
        _page = State(initialValue: initialPage)
        _filter = State(initialValue: initialFilter)
        _selecting = State(initialValue: initialSelecting)
        _selectedIDs = State(initialValue: initialSelecting ? Set(store.db.plans.prefix(2).map(\.id)) : [])
        _statisticsPlan = State(initialValue: initialStatistics)
        _editor = State(initialValue: initialEditor.map { EditorItem(plan: $0) })
    }
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            if !compact { navigation }
            if store.readOnly {
                Label(L("数据受保护 · 可使用外部配置恢复计划"), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.red).padding(8)
            }
            if compact || page == .today { today }
            else if page == .plans { plans }
            else { stats }
            Divider().opacity(0.5)
            footer
        }
        .id(store.db.preferences.language)
        .disabled(store.workdayBlocked)
        .overlay { if store.workdayBlocked { WorkdayGateView(store: store) } }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: compact ? 370 : 720, minHeight: compact ? 480 : 600)
        .sheet(item: $editor) { item in PlanEditor(store: store, initial: item.plan) }
        .sheet(item: $statisticsPlan) { plan in PlanStatisticsView(store: store, plan: plan) }
        .environment(\.locale, Localization.locale)
        .onChange(of: search) { _ in selectedIDs = [] }
        .onChange(of: store.db.plans.map(\.id)) { ids in selectedIDs.formIntersection(Set(ids)) }
        .confirmationDialog(L("删除 {0} 个计划？", deletionIDs.count), isPresented: Binding(get: { !deletionIDs.isEmpty }, set: { if !$0 { deletionIDs = [] } }), titleVisibility: .visible) {
            Button(L("删除计划及记录"), role: .destructive) {
                if store.deletePlans(deletionIDs) { selectedIDs.subtract(deletionIDs) }
                deletionIDs = []
            }
            Button(L("取消"), role: .cancel) { deletionIDs = [] }
        } message: { Text(L("将删除所选计划及其全部完成记录。删除前保留一份自动备份。")) }
        .alert("IPlan", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.clearError() } })) {
            Button(L("好"), role: .cancel) { store.clearError() }
        } message: { Text(store.error ?? "") }
    }
    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.gradient).frame(width: 40, height: 40)
                Image(systemName: "checklist").font(.title2).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("IPlan").font(.system(size: compact ? 20 : 23, weight: .bold, design: .rounded))
                Text(store.planDate.formatted(.dateTime.locale(Localization.locale).month(.wide).day().weekday(.wide)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if compact {
                Button { store.preferences { $0.pinned.toggle() } } label: {
                    Image(systemName: store.db.preferences.pinned ? "pin.fill" : "pin")
                }.buttonStyle(.borderless).help(L("窗口置顶；开启后保持显示"))
                Button(action: showMain) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.borderless).help(L("打开完整窗口"))
            }
            HStack(spacing: 0) {
                Button { create(.todo) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                        Text(compact ? L("添加") : L("添加任务")).fixedSize()
                    }.font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 36)
                }.buttonStyle(.plain)
                Menu {
                    Button(L("普通任务"), systemImage: "checklist") { create(.todo) }
                    Button(L("固定任务"), systemImage: "repeat") { create(.fixed) }
                    Button(L("到期任务"), systemImage: "calendar.badge.clock") { create(.deadline) }
                } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 30, height: 36)
                    .overlay {
                        ZStack {
                            Color.accentColor
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }.accessibilityLabel(L("选择任务类型"))
            }.background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9))
                .clipShape(RoundedRectangle(cornerRadius: 9)).disabled(store.readOnly)
        }.padding(compact ? 16 : 24)
    }
    private var navigation: some View {
        HStack {
            Picker(L("视图"), selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.title).tag($0) } }
                .labelsHidden().pickerStyle(.segmented).frame(width: 310)
            Spacer()
            Text(L("把想做的事，放进今天。")).font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal, 24).padding(.vertical, 16)
    }
    private var today: some View {
        let all = store.items
        let completed = all.filter(\.isComplete).count
        let abandoned = all.filter { store.planner.isSkipped($0, on: store.now) && !$0.isComplete }.count
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.pending.isEmpty && !all.isEmpty ? L("今天的安排已处理") : L("今天，慢慢完成。"))
                        .font(.system(size: compact ? 17 : 22, weight: .semibold))
                    Text(L("{0} 待办  ·  {1} 完成" , store.pending.count, completed) + (abandoned > 0 ? L("  ·  {0} 放弃" , abandoned) : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ZStack {
                    Circle().stroke(Color.accentColor.opacity(0.12), lineWidth: 5)
                    Circle().trim(from: 0, to: all.isEmpty ? 0 : Double(completed) / Double(all.count))
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text("\(completed)/\(all.count)").font(.system(.caption, design: .rounded).bold())
                }.frame(width: compact ? 46 : 56, height: compact ? 46 : 56)
            }.padding(compact ? 16 : 24).background(Color.accentColor.opacity(0.045))
            if !compact {
                HStack {
                    Picker(L("类型"), selection: $filter) {
                        Text(L("全部")).tag(nil as PlanKind?)
                        ForEach(PlanKind.allCases, id: \.self) { Text($0.title).tag($0 as PlanKind?) }
                    }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 370)
                    Spacer()
                    TextField(L("搜索计划"), text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                }.padding(.horizontal, 24).padding(.vertical, 12)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    let visible = all.filter { item in
                        (compact || filter == nil || item.plan.kind == filter) &&
                        (compact || search.isEmpty || item.plan.title.localizedCaseInsensitiveContains(search))
                    }
                    if visible.isEmpty { empty(L("今天留一点空间"), L("添加一个待办，按自己的节奏完成。"), "sun.max") }
                    ForEach(visible) { item in
                        TaskRow(store: store, item: item, compact: compact, edit: { editor = EditorItem(plan: item.plan) })
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86), value: all.map(\.id))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: store.db.entries)
                .padding(compact ? 12 : 24).padding(.top, compact ? 0 : -12)
            }
        }
    }
    private var visiblePlans: [Plan] {
        store.db.plans.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
    }
    private var plans: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField(L("搜索所有计划"), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                Spacer()
                Button(selecting ? L("完成选择") : L("批量删除")) { selecting.toggle(); selectedIDs = [] }
                    .disabled(store.readOnly)
            }.padding(.horizontal, 24).padding(.bottom, 12)
            if selecting {
                HStack(spacing: 12) {
                    Button(L("全选当前结果")) { selectedIDs = Set(visiblePlans.map(\.id)) }
                    Button(L("清空选择")) { selectedIDs = [] }.disabled(selectedIDs.isEmpty)
                    Text(L("已选择 {0} 项", selectedIDs.count)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("删除所选…"), role: .destructive) { deletionIDs = selectedIDs }
                        .disabled(selectedIDs.isEmpty || store.readOnly)
                }.padding(.horizontal, 24).padding(.bottom, 12)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    if visiblePlans.isEmpty { empty(L("从一个小计划开始"), L("普通待办、固定计划和到期事项，都可以从这里开始。"), "square.and.pencil") }
                    ForEach(visiblePlans) { plan in
                        HStack(spacing: 12) {
                            if selecting {
                                Toggle(L("选择 {0}", plan.title), isOn: Binding(get: { selectedIDs.contains(plan.id) }, set: { value in
                                    if value { selectedIDs.insert(plan.id) } else { selectedIDs.remove(plan.id) }
                                })).labelsHidden().toggleStyle(.checkbox)
                            }
                            Image(systemName: plan.kind.symbol).foregroundStyle(plan.kind.color).frame(width: 32)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(plan.title).fontWeight(.medium)
                                Text(plan.kind.title + " · " + plan.ruleText).font(.caption).foregroundStyle(.secondary)
                                if plan.kind == .deadline { Text(L("首次到期 ") + displayDate(plan.start)).font(.caption).foregroundStyle(.secondary) }
                                if plan.kind == .todo, let due = plan.due { Text(L("到期 ") + displayDate(due)).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if plan.target > 1 { Text("\(plan.target) \(Localization.unitTitle(plan.unit))").font(.caption).foregroundStyle(.secondary) }
                            if !selecting {
                                Button(L("编辑")) { editor = EditorItem(plan: plan) }
                                Button(L("删除"), role: .destructive) { deletionIDs = [plan.id] }
                            }
                        }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                        .contextMenu {
                            Button(L("查看此计划统计")) { statisticsPlan = plan }
                            if let completed = store.completedSingleOccurrence(plan) {
                                Button(L("再次激活")) { store.update(completed, action: "reactivate") }
                            }
                            Button(L("编辑计划")) { editor = EditorItem(plan: plan) }
                            Divider()
                            Button(L("删除计划…"), role: .destructive) { deletionIDs = [plan.id] }
                        }
                    }
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
    }
    private var stats: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(L("每一次完成，都有记录")).font(.title2.bold())
                let completed = store.db.entries.filter { $0.value.completedAt != nil }
                HStack(spacing: 12) {
                    statCard(L("累计完成"), "\(completed.count)", "checkmark.circle")
                    statCard(L("近 30 天"), "\(completed.values.filter { $0.completedAt! >= store.planner.calendar.date(byAdding: .day, value: -29, to: store.planDate)! }.count)", "calendar")
                    statCard(L("运行中计划"), "\(store.db.plans.filter { !$0.archived }.count)", "repeat")
                }
                Text(L("最近 7 天 · 完成次数")).font(.headline)
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach((-6...0).map { store.planner.calendar.date(byAdding: .day, value: $0, to: store.planDate)! }, id: \.self) { date in
                        let count = completed.values.filter { store.planner.key($0.completedAt!) == store.planner.key(date) }.count
                        VStack(spacing: 6) {
                            Text("\(count)").font(.caption).foregroundStyle(.secondary)
                            RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.gradient).frame(height: CGFloat(min(count, 20) * 5 + 5))
                            Text(date.formatted(.dateTime.locale(Localization.locale).weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 145, alignment: .bottom).padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                Text(L("按计划统计")).font(.headline)
                ForEach(store.db.plans) { plan in
                    let entries = store.db.entries.filter { $0.key.hasPrefix(plan.id.uuidString + "/") }
                    HStack {
                        Circle().fill(plan.kind.color).frame(width: 7, height: 7)
                        Text(plan.title); Spacer()
                        Text(L("{0} 次完成" , entries.values.filter { $0.completedAt != nil }.count)).foregroundStyle(.secondary)
                        Text(L("· {0} 次放弃记录" , entries.values.filter { $0.skippedOn != nil && $0.completedAt == nil }.count)).foregroundStyle(.tertiary)
                    }.font(.callout)
                }
                Text(L("统计以实际完成日期计算；每天的多次目标完成后计为一次计划完成。到期任务的放弃记录以周期计，同周期多天放弃记一条。"))
                    .font(.caption).foregroundStyle(.secondary)
                Text(L("最近完成")).font(.headline)
                ForEach(completed.sorted { $0.value.completedAt! > $1.value.completedAt! }.prefix(20), id: \.key) { key, entry in
                    let plan = store.db.plans.first { key.hasPrefix($0.id.uuidString + "/") }
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(plan?.kind.color ?? .accentColor)
                        Text(entry.completionDetails?.title ?? plan?.title ?? L("历史任务"))
                        Spacer()
                        Text(displayDate(entry.completedAt!, time: true)).foregroundStyle(.secondary)
                    }.font(.caption)
                }
            }.padding(24)
        }
    }
    private var footer: some View {
        HStack {
            if compact {
                Text(store.db.preferences.pinned ? L("已置顶") : L("点击外部收起"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label(L("仅存本机"), systemImage: "internaldrive").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.horizontal, compact ? 16 : 24).padding(.vertical, 12)
    }
    private func create(_ kind: PlanKind) {
        var p = Plan(title: "", kind: kind, rhythm: kind == .fixed ? .daily : .once, start: store.planDate)
        p.monthDays = [store.planner.calendar.component(.day, from: store.now)]
        editor = EditorItem(plan: p)
    }
    private func empty(_ title: String, _ description: String, _ symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 32, weight: .light)).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Text(description).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { create(.todo) } label: {
                Text(L("添加任务")).font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .foregroundStyle(.white).background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9))
            }.buttonStyle(.plain)
        }.frame(maxWidth: .infinity).padding(.vertical, 40)
    }
    private func statCard(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 30, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct TaskRow: View {
    @ObservedObject var store: PlanStore
    let item: Occurrence
    let compact: Bool
    let edit: () -> Void
    var skipped: Bool { store.planner.isSkipped(item, on: store.now) }
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false
    var handled: Bool { item.isComplete || skipped }
    var primaryInk: Color { handled ? .secondary : .primary }
    var secondaryInk: Color { .secondary }
    var accentInk: Color { item.plan.kind.color.opacity(handled ? 0.5 : 1) }
    var urgent: Bool { item.plan.kind == .deadline && store.planner.day(item.date) <= store.planDate && !handled }
    var tintOpacity: Double { compact || handled ? 0 : colorScheme == .dark ? 0.07 : 0.025 }
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button { store.update(item, action: "toggle") } label: {
                Image(systemName: item.isComplete ? "checkmark.circle.fill" : skipped ? "minus.circle" : "circle")
                    .font(.system(size: 23, weight: .light)).foregroundStyle(accentInk)
            }.buttonStyle(.plain).disabled(item.isComplete).help(item.isComplete ? L("已完成；右键选择再次激活") : L("标记完成"))
                .accessibilityLabel(item.isComplete ? L("已完成 {0}" , item.plan.title) : L("完成 {0}" , item.plan.title))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.plan.title).font(.system(size: compact ? 13 : 14, weight: .medium))
                    .strikethrough(item.isComplete || skipped).foregroundStyle(primaryInk)
                HStack(spacing: 5) {
                    Circle().fill(accentInk).frame(width: 5, height: 5)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(urgent ? item.plan.kind.color : secondaryInk)
                }
                if !compact && !item.plan.note.isEmpty { Text(item.plan.note).font(.caption).foregroundStyle(secondaryInk).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if skipped && !item.isComplete {
                Button(L("恢复")) { store.update(item, action: "restore") }.font(.caption).buttonStyle(.plain).foregroundStyle(accentInk)
            } else if item.plan.target > 1 {
                HStack(spacing: 5) {
                    if !compact && !item.isComplete && item.entry.progress > 0 { Button { store.update(item, action: "minus") } label: { Image(systemName: "minus") }.buttonStyle(.plain).foregroundStyle(accentInk) }
                    Text("\(item.entry.progress)/\(item.plan.target)").font(.system(.caption, design: .rounded)).monospacedDigit().foregroundStyle(secondaryInk)
                    if !item.isComplete { Button { store.update(item, action: "plus") } label: { Image(systemName: "plus.circle.fill").font(.title3) }.buttonStyle(.plain).foregroundStyle(accentInk).help(L("增加 1 {0}" , Localization.unitTitle(item.plan.unit))) }
                }
            }
        }.padding(compact ? 12 : 16)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay { RoundedRectangle(cornerRadius: 12).fill(item.plan.kind.color.opacity(tintOpacity)) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(item.plan.kind.color.opacity(compact ? 0 : hovered ? 0.23 : handled ? 0.04 : 0.10), lineWidth: 1)
            }
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(accentInk.opacity(0.65))
                    .frame(width: 3).padding(.vertical, compact ? 15 : 18).padding(.leading, compact ? 0 : 1)
            }
            .onHover { hovered = $0 }
            .contextMenu {
                Button(item.isComplete ? L("再次激活") : L("标记完成")) { store.update(item, action: item.isComplete ? "reactivate" : "toggle") }
                if !item.isComplete { Button(skipped ? L("恢复今天的任务") : L("今天放弃")) { store.update(item, action: skipped ? "restore" : "skip") } }
                if !item.isComplete && item.plan.target > 1 && item.entry.progress > 0 { Button(L("减少一次")) { store.update(item, action: "minus") } }
                Divider(); Button(L("编辑计划"), action: edit)
            }.disabled(store.readOnly)
    }
    var overdue: Bool { item.plan.kind == .deadline && store.planner.day(item.date) < store.planDate && !item.isComplete }
    var subtitle: String {
        if item.isComplete { return L("已完成 · ") + item.plan.kind.title }
        if skipped { return L("今天已放弃") }
        if item.plan.kind == .fixed { return item.plan.ruleText + (item.plan.target > 1 ? " · \(item.plan.target) \(Localization.unitTitle(item.plan.unit))" : "") }
        if item.plan.kind == .todo && item.plan.due == nil { return L("普通任务 · 无截止日期") }
        let offset = store.planner.calendar.dateComponents([.day], from: store.planDate, to: item.date).day ?? 0
        if offset < 0 { return (offset == -1 ? L("已逾期 1 天 · ") : L("已逾期 {0} 天 · " , -offset)) + displayDate(item.date) }
        if offset == 0 { return L("今天到期") }
        return (offset == 1 ? L("还有 1 天 · ") : L("还有 {0} 天 · " , offset)) + displayDate(item.date)
    }
}

struct PlanEditor: View {
    @ObservedObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Plan
    @State private var validation: DataIssue?
    let isExisting: Bool
    init(store: PlanStore, initial: Plan) {
        self.store = store; _draft = State(initialValue: initial)
        isExisting = store.db.plans.contains { $0.id == initial.id }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(isExisting ? L("编辑计划") : L("添加{0}", Localization.isEnglish ? draft.kind.title.lowercased() : draft.kind.title), systemImage: draft.kind.symbol)
                    .font(.title2.bold()).foregroundStyle(draft.kind.color)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }
            if !isExisting {
                Picker(L("类型"), selection: $draft.kind) { Text(L("普通任务")).tag(PlanKind.todo); Text(L("固定任务")).tag(PlanKind.fixed); Text(L("到期任务")).tag(PlanKind.deadline) }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.kind) { kind in draft.rhythm = kind == .fixed ? .daily : .once; draft.target = 1; draft.weeklyMode = nil }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("想做什么")).font(.caption).foregroundStyle(.secondary)
                TextField(L("例如：学习 15 个单词"), text: $draft.title).textFieldStyle(.roundedBorder)
            }
            TextField(L("备注（可选）"), text: $draft.note).textFieldStyle(.roundedBorder)
            if draft.kind == .fixed {
                Picker(L("出现频率"), selection: $draft.rhythm) {
                    ForEach(availableRhythms, id: \.self) { rhythm in Text(rhythm.title).tag(rhythm) }
                }.pickerStyle(.segmented)
            } else if draft.kind == .deadline {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(L("重复（可选）")).font(.caption).foregroundStyle(.secondary)
                        ForEach([Rhythm.monthly, .yearly], id: \.self) { rhythm in
                            choice(rhythm.title, selected: draft.rhythm == rhythm) {
                                draft.rhythm = draft.rhythm == rhythm ? .once : rhythm
                            }.frame(width: 80)
                        }
                    }
                    Text(draft.rhythm == .once ? L("到期一次 · 不重复") : L("再次点击已选周期可取消重复，保留到期日。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if draft.kind == .fixed && draft.rhythm == .weekly {
                VStack(alignment: .leading, spacing: 8) {
                    if store.db.preferences.workday.enabled || draft.weeklyMode != nil {
                        Text(L("每周规则（四选一）")).font(.caption).foregroundStyle(.secondary)
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                choice(L("指定星期"), selected: draft.weeklyMode == nil) { draft.weeklyMode = nil }
                                choice(L("工作日（自定义）"), selected: draft.weeklyMode == .customWorkday) { draft.weeklyMode = .customWorkday }
                            }
                            HStack(spacing: 8) {
                                choice(L("大小周休六日"), selected: draft.weeklyMode?.isAB == true && !store.planner.abSaturdayWorks(draft, on: store.planDate)) { selectAB(.abWeekendOff) }
                                choice(L("大小周休日"), selected: draft.weeklyMode?.isAB == true && store.planner.abSaturdayWorks(draft, on: store.planDate)) { selectAB(.abSundayOff) }
                            }
                        }
                    }
                    if draft.weeklyMode == nil {
                        Text(L("在这些日子进入今日计划")).font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 7) {
                            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                                let names = [L("日"), L("一"), L("二"), L("三"), L("四"), L("五"), L("六")]
                                choice(names[day - 1], selected: draft.weekdays.contains(day)) { toggle(day, in: &draft.weekdays) }
                            }
                        }
                        HStack {
                            Button(L("周一至周五")) { draft.weekdays = [2, 3, 4, 5, 6] }
                            Button(L("周末")) { draft.weekdays = [1, 7] }
                        }.font(.caption)
                    } else if draft.weeklyMode == .customWorkday {
                        Text(L("仅在已确认的工作日进入今日计划。切回指定星期时保留之前选择的日期。"))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("按钮表示本周休息方式，下周自动轮替；周一至周五跟随工作日结果，周六按 AB 周轮替，周日休息，手动确认优先。"))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if draft.weeklyMode != nil && !store.db.preferences.workday.enabled {
                        Text(L("自定义渠道已关闭，暂按周一至周五及 AB 周规则计算。"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if draft.kind == .fixed && draft.rhythm == .monthly {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("每月日期 · 可多选")).font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                        ForEach(1...31, id: \.self) { day in choice("\(day)", selected: draft.monthDays.contains(day)) { toggle(day, in: &draft.monthDays) } }
                    }
                    HStack {
                        Button(L("重置")) { draft.monthDays = [] }
                        Button(L("反选")) { draft.monthDays = (1...31).filter { !draft.monthDays.contains($0) } }
                    }.font(.caption)
                    Text(L("当月没有所选日期时，该日期跳过。例：31 日不会移到 30 日。"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if draft.kind == .deadline && !availableRhythms.contains(draft.rhythm) {
                Text(L("此任务使用旧版按天或按周重复规则。请选择每月、每年，或改为不重复后保存；取消不会改变原规则。"))
                    .font(.caption).foregroundStyle(.secondary)
                Button(L("改为不重复")) { draft.rhythm = .once }
            }
            if draft.kind == .deadline && [.monthly, .yearly].contains(draft.rhythm) {
                Stepper(L("每 {0} " , draft.interval) + intervalUnit, value: $draft.interval, in: 1...365)
            }
            if draft.kind == .todo {
                Toggle(L("设置到期日期"), isOn: Binding(get: { draft.due != nil }, set: { enabled in draft.due = enabled ? (draft.due ?? Date()) : nil }))
                    .toggleStyle(.checkbox)
                if draft.due != nil {
                    LocalDateField(title: L("到期日"), date: Binding(get: { draft.due ?? Date() }, set: { draft.due = $0 }))
                }
            } else {
                LocalDateField(title: draft.kind == .fixed ? L("开始日期") : draft.rhythm == .once ? L("到期日") : L("首次到期日"), date: $draft.start)
            }
            Text(draft.kind == .todo ? L("普通待办，未完成会一直保留。到期日期可选，不设置就没有截止限制。") : draft.kind == .fixed ? L("只在指定日期出现；今天未完成不会积压到明天。右键可标记今天放弃。") : L("创建后即可在清单中处理。到期未完成会持续保留；重复任务按周期分别记录。月末/闰日到期在短月份取最后一天。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if isExisting { Text(L("修改重复规则会影响后续清单；已保存的完成记录保留。")) .font(.caption2).foregroundStyle(.secondary) }
            if let validation { Text(validation.errorDescription ?? "").font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer(); Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存计划")) {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard availableRhythms.contains(draft.rhythm) else { validation = .invalid("请选择不重复、每月或每年。"); return }
                    if let key = draft.validationKey { validation = .invalid(key); return }
                    let before = store.db; store.upsert(draft)
                    if store.db != before || store.db.plans.contains(draft) { dismiss() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.id(store.db.preferences.language)
            .padding(26).frame(width: Localization.isEnglish ? 520 : 460).background(Color(nsColor: .windowBackgroundColor))
    }
    private func selectAB(_ mode: WeeklyMode) {
        draft.weeklyMode = mode; draft.weekAnchor = store.planner.key(store.planner.monday(of: store.planDate))
    }
    var availableRhythms: [Rhythm] { draft.kind == .todo ? [.once] : draft.kind == .fixed ? [.daily, .weekly, .monthly] : [.once, .monthly, .yearly] }
    var intervalUnit: String {
        if Localization.isEnglish { return draft.rhythm == .monthly ? (draft.interval == 1 ? "month" : "months") : (draft.interval == 1 ? "year" : "years") }
        switch draft.rhythm { case .daily: return L("天"); case .weekly: return L("周"); case .monthly: return L("个月"); default: return L("年") } }
    private func toggle(_ n: Int, in array: inout [Int]) { if array.contains(n) { array.removeAll { $0 == n } } else { array.append(n) } }
    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity).padding(.vertical, 7).foregroundStyle(selected ? .white : .primary)
                .background(selected ? draft.kind.color : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6)) }
            .buttonStyle(.plain).accessibilityValue(selected ? L("已选择") : L("未选择"))
    }
}

struct PlanStatisticsView: View {
    @ObservedObject var store: PlanStore
    let plan: Plan
    @Environment(\.dismiss) private var dismiss
    private var records: [(key: String, value: Entry)] {
        store.db.entries.filter { $0.key.hasPrefix(plan.id.uuidString + "/") && $0.value.completionCleared != true }.sorted { $0.key > $1.key }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Circle().fill(plan.kind.color).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.title).font(.title2.bold())
                    Text(plan.ruleText + L(" · 单独统计")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 12) {
                metric(L("累计完成"), records.filter { $0.value.completedAt != nil }.count)
                metric(L("近 30 天完成"), records.filter { record in
                    guard let completed = record.value.completedAt else { return false }
                    return completed >= store.planner.calendar.date(byAdding: .day, value: -29, to: store.planDate)!
                }.count)
                metric(L("放弃记录"), records.filter { $0.value.skippedOn != nil && $0.value.completedAt == nil }.count)
            }
            Text(L("近 7 天 · 完成次数")).font(.headline)
            HStack(alignment: .bottom, spacing: 12) {
                ForEach((-6...0).map { store.planner.calendar.date(byAdding: .day, value: $0, to: store.planDate)! }, id: \.self) { date in
                    let count = records.filter { record in record.value.completedAt.map { store.planner.key($0) == store.planner.key(date) } ?? false }.count
                    VStack(spacing: 6) {
                        Text("\(count)").font(.caption)
                        RoundedRectangle(cornerRadius: 4).fill(plan.kind.color.opacity(0.65)).frame(height: CGFloat(min(count, 12) * 6 + 4))
                        Text(date.formatted(.dateTime.locale(Localization.locale).weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }
            }.frame(height: 110, alignment: .bottom)
            Divider()
            Text(L("按计划日期查看记录")).font(.headline)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if records.isEmpty { Text(L("还没有记录，完成第一次计划后就能在这里查看。")).foregroundStyle(.secondary).padding(.vertical, 24) }
                    ForEach(records, id: \.key) { record in
                        HStack(alignment: .top) {
                            Text(record.key.hasSuffix("/once") ? L("普通任务") : String(record.key.suffix(10))).monospacedDigit()
                            Spacer()
                            if let completed = record.value.completedAt {
                                VStack(alignment: .trailing, spacing: 3) {
                                    Label(L("已完成"), systemImage: "checkmark.circle.fill").foregroundStyle(plan.kind.color)
                                    Text(displayDate(completed, time: true)).font(.caption2).foregroundStyle(.secondary)
                                }
                            } else if let skipped = record.value.skippedOn {
                                Text(L("放弃于 {0}" , skipped)).foregroundStyle(.secondary)
                            } else { Text(L("未完成")).foregroundStyle(.secondary) }
                        }.font(.callout)
                            .contextMenu {
                                if record.value.completedAt != nil {
                                    Button(L("再次激活")) {
                                        store.update(Occurrence(plan: plan, date: plan.due ?? plan.start, entry: record.value, id: record.key), action: "reactivate")
                                    }
                                }
                            }
                    }
                }
            }
            Text(L("按实际完成时间统计；到期任务同一周期多次放弃仅保留最后一次。未操作的日期不生成记录。"))
                .font(.caption2).foregroundStyle(.secondary)
        }.id(store.db.preferences.language)
            .padding(24).frame(width: 540, height: 560).background(Color(nsColor: .windowBackgroundColor))
    }
    private func metric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(value)").font(.system(size: 26, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(plan.kind.color.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }
}

// NSDatePicker honors the selected locale for field order as well as display text.
private struct LocalDateField: View {
    let title: String
    @Binding var date: Date
    var body: some View {
        HStack { Text(title); NativeDateField(date: $date).frame(width: 140, height: 24) }
    }
}
private struct NativeDateField: NSViewRepresentable {
    @Binding var date: Date
    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }
    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay]
        picker.target = context.coordinator; picker.action = #selector(Coordinator.changed(_:))
        return picker
    }
    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        picker.locale = Localization.locale; picker.dateValue = date
    }
    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(date: Binding<Date>) { self.date = date }
        @objc func changed(_ picker: NSDatePicker) { date.wrappedValue = picker.dateValue }
    }
}
