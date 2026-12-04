import SwiftUI
import AppKit

extension PlanKind {
    var color: Color { self == .todo ? Color(red: 0.70, green: 0.48, blue: 0.04) : self == .fixed ? Color(red: 0.23, green: 0.43, blue: 0.89) : Color(red: 0.85, green: 0.28, blue: 0.34) }
    var symbol: String { self == .todo ? "checklist" : self == .fixed ? "repeat" : "calendar.badge.clock" }
}
enum Page: String, CaseIterable {
    case today, plans, stats
    var title: String {
        switch self { case .today: return L(.tabsToday); case .plans: return L(.tabsPlans); case .stats: return L(.tabsHistory) }
    }
}
struct EditorItem: Identifiable { var plan: Plan; var id: UUID { plan.id } }

struct RootView: View {
    @ObservedObject var store: PlanStore
    @ObservedObject var windowNavigation: WindowNavigation
    var compact = false
    var showSettings: (() -> Void)?
    var showMain: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var page: Page { windowNavigation.mainPage }
    @State private var editor: EditorItem?
    @State private var statisticsPlan: Plan?
    @State private var deletionIDs: Set<UUID> = []
    @State private var selecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var search = ""
    @State private var filter: PlanKind?
    init(store: PlanStore, windowNavigation: WindowNavigation, compact: Bool = false, initialEditor: Plan? = nil, initialStatistics: Plan? = nil, initialFilter: PlanKind? = nil, initialSelecting: Bool = false, showSettings: (() -> Void)? = nil, showMain: @escaping () -> Void) {
        self.store = store; self.compact = compact; self.showMain = showMain
        self.windowNavigation = windowNavigation
        self.showSettings = showSettings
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
                Label(L(.dataProtected), systemImage: "exclamationmark.triangle")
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
        .confirmationDialog(L(.plansDeleteTitle, deletionIDs.count), isPresented: Binding(get: { !deletionIDs.isEmpty }, set: { if !$0 { deletionIDs = [] } }), titleVisibility: .visible) {
            Button(L(.actionDeletePlansRecords), role: .destructive) {
                if store.deletePlans(deletionIDs) { selectedIDs.subtract(deletionIDs) }
                deletionIDs = []
            }
            Button(L(.actionCancel), role: .cancel) { deletionIDs = [] }
        } message: { Text(L(.plansDeleteMessage)) }
        .alert("IPlan", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.clearError() } })) {
            Button(L(.actionOk), role: .cancel) { store.clearError() }
        } message: { Text(store.error ?? "") }
    }
    private var header: some View {
        let newTaskKind = defaultNewTaskKind
        return HStack(spacing: 12) {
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
                }.buttonStyle(.borderless).help(L(.panelPinHint))
                Button(action: showMain) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.borderless).help(L(.menuOpenMainWindow))
            } else if let showSettings {
                Button(action: showSettings) {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: "gearshape").frame(width: 16, height: 16).accessibilityHidden(true)
                        Text(L(.settingsTitle))
                    }
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize().padding(.horizontal, 8).frame(height: 36)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help(L(.actionOpenSettings))
            }
            HStack(spacing: 0) {
                Button { create(newTaskKind) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                        Text(compact ? L(.actionAdd) : L(.actionAddTask)).fixedSize()
                    }.font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 36)
                }.buttonStyle(.plain)
                Menu {
                    Button(L(.taskKindTodo), systemImage: "checklist") { create(.todo) }
                    Button(L(.taskKindFixed), systemImage: "repeat") { create(.fixed) }
                    Button(L(.taskKindDeadline), systemImage: "calendar.badge.clock") { create(.deadline) }
                } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 30, height: 36)
                    .overlay {
                        ZStack {
                            Color.accentColor
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }.accessibilityLabel(L(.taskChooseType))
            }.background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9))
                .clipShape(RoundedRectangle(cornerRadius: 9)).disabled(store.readOnly)
        }.padding(compact ? 16 : 24)
    }
    private var navigation: some View {
        HStack {
            Picker(L(.navigationView), selection: $windowNavigation.mainPage) { ForEach(Page.allCases, id: \.self) { Text($0.title).tag($0) } }
                .labelsHidden().pickerStyle(.segmented).frame(width: 310)
            Spacer()
            Text(L(.appTagline)).font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal, 24).padding(.vertical, 16)
    }
    private var today: some View {
        let all = store.items
        let completed = all.filter(\.isComplete).count
        let abandoned = all.filter { store.planner.isSkipped($0, on: store.now) && !$0.isComplete }.count
        return VStack(spacing: 0) {
            if !compact || store.db.preferences.showPanelSummary {
                todaySummary(total: all.count, completed: completed, skipped: abandoned)
            }
            if !compact {
                HStack {
                    Picker(L(.editorType), selection: $filter) {
                        Text(L(.taskFilterAll)).tag(nil as PlanKind?)
                        ForEach(PlanKind.allCases, id: \.self) { Text($0.title).tag($0 as PlanKind?) }
                    }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 370)
                    Spacer()
                    TextField(L(.todaySearch), text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                }.padding(.horizontal, 24).padding(.vertical, 12)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    let visible = all.filter { item in
                        (compact || filter == nil || item.plan.kind == filter) &&
                        (compact || search.isEmpty || item.plan.title.localizedCaseInsensitiveContains(search))
                    }
                    if visible.isEmpty { empty(L(.todayEmptyTitle), L(.todayEmptyMessage), "sun.max") }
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
    private func todaySummary(total: Int, completed: Int, skipped: Int) -> some View {
        let pending = total - completed - skipped
        let heading = compact
            ? L(PanelEncouragement.key(for: store.planDate, calendar: store.planner.calendar))
            : L(pending == 0 && total > 0 ? .todayHandled : .todayHeading)
        let count = L(.todaySummary, pending, completed) + (skipped > 0 ? L(.todaySkippedSummary, skipped) : "")
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(heading)
                    .font(.system(size: compact ? 17 : 22, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(count).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            ZStack {
                Circle().stroke(Color.accentColor.opacity(0.12), lineWidth: 5)
                Circle().trim(from: 0, to: total == 0 ? 0 : Double(completed) / Double(total))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(completed)/\(total)").font(.system(.caption, design: .rounded).bold())
            }.frame(width: compact ? 46 : 56, height: compact ? 46 : 56)
        }.padding(compact ? 16 : 24).background(Color.accentColor.opacity(0.045))
    }
    private var visiblePlans: [Plan] {
        store.db.plans.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
    }
    private var plans: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField(L(.plansSearch), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                Spacer()
                Button(selecting ? L(.plansDoneSelecting) : L(.plansBulkDelete)) { selecting.toggle(); selectedIDs = [] }
                    .disabled(store.readOnly)
            }.padding(.horizontal, 24).padding(.bottom, 12)
            if selecting {
                HStack(spacing: 12) {
                    Button(L(.plansSelectResults)) { selectedIDs = Set(visiblePlans.map(\.id)) }
                    Button(L(.plansClearSelection)) { selectedIDs = [] }.disabled(selectedIDs.isEmpty)
                    Text(L(.plansSelectedSummary, selectedIDs.count)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L(.plansDeleteSelected), role: .destructive) { deletionIDs = selectedIDs }
                        .disabled(selectedIDs.isEmpty || store.readOnly)
                }.padding(.horizontal, 24).padding(.bottom, 12)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    if visiblePlans.isEmpty { empty(L(.plansEmptyTitle), L(.plansEmptyMessage), "square.and.pencil") }
                    ForEach(visiblePlans) { plan in
                        HStack(spacing: 12) {
                            if selecting {
                                Toggle(L(.plansSelectAccessibility, plan.title), isOn: Binding(get: { selectedIDs.contains(plan.id) }, set: { value in
                                    if value { selectedIDs.insert(plan.id) } else { selectedIDs.remove(plan.id) }
                                })).labelsHidden().toggleStyle(.checkbox)
                            }
                            Image(systemName: plan.kind.symbol).foregroundStyle(plan.kind.color).frame(width: 32)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(plan.title).fontWeight(.medium)
                                let priority = plan.kind == .todo ? " · \(plan.effectiveTodoPriority.rawValue)" : ""
                                Text(plan.kind.title + priority + " · " + plan.ruleText).font(.caption).foregroundStyle(.secondary)
                                if plan.kind == .deadline { Text(L(.taskFirstDuePrefix) + displayDate(plan.start)).font(.caption).foregroundStyle(.secondary) }
                                if plan.kind == .todo, let due = plan.due { Text(L(.taskDuePrefix) + displayDate(due)).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if plan.target > 1 { Text("\(plan.target) \(Localization.unitTitle(plan.unit))").font(.caption).foregroundStyle(.secondary) }
                            if !selecting {
                                Button(L(.actionEdit)) { editor = EditorItem(plan: plan) }
                                Button(L(.actionDelete), role: .destructive) { deletionIDs = [plan.id] }
                            }
                        }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                        .contextMenu {
                            Button(L(.actionViewStatistics)) { statisticsPlan = plan }
                            if let completed = store.completedSingleOccurrence(plan) {
                                Button(L(.actionReactivate)) { store.update(completed, action: "reactivate") }
                            }
                            Button(L(.actionEditPlan)) { editor = EditorItem(plan: plan) }
                            Divider()
                            Button(L(.actionDeletePlan), role: .destructive) { deletionIDs = [plan.id] }
                        }
                    }
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
    }
    private var stats: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(L(.historyHeading)).font(.title2.bold())
                    Spacer()
                    CompletionExportMenu(export: store.exportCompletionReport)
                }
                let completed = store.db.entries.filter { $0.value.completedAt != nil }
                HStack(spacing: 12) {
                    statCard(L(.historyTotal), "\(completed.count)", "checkmark.circle")
                    statCard(L(.historyLastThirtyDays), "\(completed.values.filter { $0.completedAt! >= store.planner.calendar.date(byAdding: .day, value: -29, to: store.planDate)! }.count)", "calendar")
                    statCard(L(.historyActivePlans), "\(store.db.plans.filter { !$0.archived }.count)", "repeat")
                }
                Text(L(.historyLastSevenDays)).font(.headline)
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
                Text(L(.historyByPlan)).font(.headline)
                ForEach(store.db.plans) { plan in
                    let entries = store.db.entries.filter { $0.key.hasPrefix(plan.id.uuidString + "/") }
                    HStack {
                        Circle().fill(plan.kind.color).frame(width: 7, height: 7)
                        Text(plan.title); Spacer()
                        Text(L(.historyCompletedCount , entries.values.filter { $0.completedAt != nil }.count)).foregroundStyle(.secondary)
                        Text(L(.historySkipCount , entries.values.filter { $0.skippedOn != nil && $0.completedAt == nil }.count)).foregroundStyle(.tertiary)
                    }.font(.callout)
                }
                Text(L(.historyCountingHint))
                    .font(.caption).foregroundStyle(.secondary)
                Text(L(.historyRecent)).font(.headline)
                ForEach(completed.sorted { $0.value.completedAt! > $1.value.completedAt! }.prefix(20), id: \.key) { key, entry in
                    let plan = store.db.plans.first { key.hasPrefix($0.id.uuidString + "/") }
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(plan?.kind.color ?? .accentColor)
                        Text(entry.completionDetails?.title ?? plan?.title ?? L(.historyPastTask))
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
                Text(store.db.preferences.pinned ? L(.panelPinned) : L(.panelDismissHint))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label(L(.dataLocalStorage), systemImage: "internaldrive").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.horizontal, compact ? 16 : 24).padding(.vertical, 12)
    }
    private func create(_ kind: PlanKind) {
        var p = Plan(title: "", kind: kind, rhythm: kind == .fixed ? .daily : .once, start: store.planDate)
        p.monthDays = [store.planner.calendar.component(.day, from: store.now)]
        editor = EditorItem(plan: p)
    }
    private var defaultNewTaskKind: PlanKind {
        (!compact && page == .today ? filter : nil) ?? .todo
    }
    private func empty(_ title: String, _ description: String, _ symbol: String) -> some View {
        let newTaskKind = defaultNewTaskKind
        return VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 32, weight: .light)).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Text(description).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { create(newTaskKind) } label: {
                Text(L(.actionAddTask)).font(.system(size: 13, weight: .semibold))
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

struct CompletionExportMenu: View {
    let export: (CompletionPeriod) -> Void

    var body: some View {
        Menu {
            ForEach(CompletionPeriod.allCases, id: \.self) { period in
                Button(period.title) { export(period) }
            }
        } label: {
            Label(L(.menuExportCompletions), systemImage: "square.and.arrow.up")
        }
        .fixedSize()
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
            }.buttonStyle(.plain).disabled(item.isComplete).help(item.isComplete ? L(.taskCompletedHint) : L(.actionMarkComplete))
                .accessibilityLabel(item.isComplete ? L(.taskAccessibilityCompleted , item.plan.title) : L(.taskAccessibilityComplete , item.plan.title))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.plan.title).font(.system(size: compact ? 13 : 14, weight: .medium))
                    .strikethrough(item.isComplete || skipped).foregroundStyle(primaryInk)
                HStack(spacing: 5) {
                    Circle().fill(accentInk).frame(width: 5, height: 5)
                    let priority = item.plan.kind == .todo ? "\(item.plan.effectiveTodoPriority.rawValue) · " : ""
                    Text(priority + subtitle).font(.system(size: 11)).foregroundStyle(urgent ? item.plan.kind.color : secondaryInk)
                }
                if (!compact || store.db.preferences.panelNoteKinds.contains(item.plan.kind)) && !item.plan.note.isEmpty {
                    Text(item.plan.note).font(.caption).foregroundStyle(secondaryInk).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if skipped && !item.isComplete {
                Button(L(.actionRestore)) { store.update(item, action: "restore") }.font(.caption).buttonStyle(.plain).foregroundStyle(accentInk)
            } else if item.plan.target > 1 {
                HStack(spacing: 5) {
                    if !compact && !item.isComplete && item.entry.progress > 0 { Button { store.update(item, action: "minus") } label: { Image(systemName: "minus") }.buttonStyle(.plain).foregroundStyle(accentInk) }
                    Text("\(item.entry.progress)/\(item.plan.target)").font(.system(.caption, design: .rounded)).monospacedDigit().foregroundStyle(secondaryInk)
                    if !item.isComplete { Button { store.update(item, action: "plus") } label: { Image(systemName: "plus.circle.fill").font(.title3) }.buttonStyle(.plain).foregroundStyle(accentInk).help(L(.taskAddCount , Localization.unitTitle(item.plan.unit))) }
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
                Button(item.isComplete ? L(.actionReactivate) : L(.actionMarkComplete)) { store.update(item, action: item.isComplete ? "reactivate" : "toggle") }
                if !item.isComplete { Button(skipped ? L(.actionRestoreToday) : L(.actionSkipToday)) { store.update(item, action: skipped ? "restore" : "skip") } }
                if !item.isComplete && item.plan.target > 1 && item.entry.progress > 0 { Button(L(.actionDecreaseCount)) { store.update(item, action: "minus") } }
                Divider(); Button(L(.actionEditPlan), action: edit)
            }.disabled(store.readOnly)
    }
    var overdue: Bool { item.plan.kind == .deadline && store.planner.day(item.date) < store.planDate && !item.isComplete }
    var subtitle: String {
        if item.isComplete { return L(.taskCompletedPrefix) + item.plan.kind.title }
        if skipped { return L(.taskSkippedToday) }
        if item.plan.kind == .fixed { return item.plan.ruleText + (item.plan.target > 1 ? " · \(item.plan.target) \(Localization.unitTitle(item.plan.unit))" : "") }
        if item.plan.kind == .todo && item.plan.due == nil { return L(.taskTodoUndated) }
        let offset = store.planner.calendar.dateComponents([.day], from: store.planDate, to: item.date).day ?? 0
        if offset < 0 { return (offset == -1 ? L(.taskOverdueOne) : L(.taskOverdueMany , -offset)) + displayDate(item.date) }
        if offset == 0 { return L(.taskDueToday) }
        return (offset == 1 ? L(.taskDueInOne) : L(.taskDueInMany , offset)) + displayDate(item.date)
    }
}

struct PlanEditor: View {
    @ObservedObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Plan
    @State private var validation: DataIssue?
    @State private var confirmingDeletion = false
    let isExisting: Bool
    init(store: PlanStore, initial: Plan) {
        self.store = store; _draft = State(initialValue: initial)
        isExisting = store.db.plans.contains { $0.id == initial.id }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(isExisting ? L(.actionEditPlan) : L(.actionAddKind, Localization.isEnglish ? draft.kind.title.lowercased() : draft.kind.title), systemImage: draft.kind.symbol)
                    .font(.title2.bold()).foregroundStyle(draft.kind.color)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }
            if !isExisting {
                Picker(L(.editorType), selection: $draft.kind) { Text(L(.taskKindTodo)).tag(PlanKind.todo); Text(L(.taskKindFixed)).tag(PlanKind.fixed); Text(L(.taskKindDeadline)).tag(PlanKind.deadline) }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.kind) { kind in draft.rhythm = kind == .fixed ? .daily : .once; draft.target = 1; draft.weeklyMode = nil }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L(.editorTitle)).font(.caption).foregroundStyle(.secondary)
                TextField(L(.editorTitlePlaceholder), text: $draft.title).textFieldStyle(.roundedBorder)
            }
            TextField(L(.editorNotePlaceholder), text: $draft.note).textFieldStyle(.roundedBorder)
            if draft.kind == .todo {
                Picker(L(.editorTodoPriority), selection: $draft.effectiveTodoPriority) {
                    ForEach(TodoPriority.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            if draft.kind == .fixed {
                Picker(L(.editorFrequency), selection: $draft.rhythm) {
                    ForEach(availableRhythms, id: \.self) { rhythm in Text(rhythm.title).tag(rhythm) }
                }.pickerStyle(.segmented)
            } else if draft.kind == .deadline {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(L(.editorRepeatOptional)).font(.caption).foregroundStyle(.secondary)
                        ForEach([Rhythm.monthly, .yearly], id: \.self) { rhythm in
                            choice(rhythm.title, selected: draft.rhythm == rhythm) {
                                draft.rhythm = draft.rhythm == rhythm ? .once : rhythm
                            }.frame(width: 80)
                        }
                    }
                    Text(draft.rhythm == .once ? L(.scheduleOnce) : L(.editorCancelRepeatHint))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if draft.kind == .fixed && draft.rhythm == .weekly {
                VStack(alignment: .leading, spacing: 8) {
                    if store.db.preferences.workday.enabled || draft.weeklyMode != nil {
                        Text(L(.weeklyRule)).font(.caption).foregroundStyle(.secondary)
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                choice(L(.weeklySelectedDays), selected: draft.weeklyMode == nil) { draft.weeklyMode = nil }
                                choice(L(.weeklyCustom), selected: draft.weeklyMode == .customWorkday) { draft.weeklyMode = .customWorkday }
                            }
                            HStack(spacing: 8) {
                                choice(L(.weeklyAbWeekendOff), selected: draft.weeklyMode?.isAB == true && !store.planner.abSaturdayWorks(draft, on: store.planDate)) { selectAB(.abWeekendOff) }
                                choice(L(.weeklyAbSundayOff), selected: draft.weeklyMode?.isAB == true && store.planner.abSaturdayWorks(draft, on: store.planDate)) { selectAB(.abSundayOff) }
                            }
                        }
                    }
                    if draft.weeklyMode == nil {
                        Text(L(.weeklyDaysHint)).font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 7) {
                            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                                let names = [L(.weekdaySunday), L(.weekdayMonday), L(.weekdayTuesday), L(.weekdayWednesday), L(.weekdayThursday), L(.weekdayFriday), L(.weekdaySaturday)]
                                choice(names[day - 1], selected: draft.weekdays.contains(day)) { toggle(day, in: &draft.weekdays) }
                            }
                        }
                        HStack {
                            Button(L(.weeklyWeekdays)) { draft.weekdays = [2, 3, 4, 5, 6] }
                            Button(L(.weeklyWeekend)) { draft.weekdays = [1, 7] }
                        }.font(.caption)
                    } else if draft.weeklyMode == .customWorkday {
                        Text(L(.weeklyCustomHint))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L(.weeklyAbHint))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if draft.weeklyMode != nil && !store.db.preferences.workday.enabled {
                        Text(L(.weeklyFallbackHint))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if draft.kind == .fixed && draft.rhythm == .monthly {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L(.monthlyDays)).font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                        ForEach(1...31, id: \.self) { day in choice("\(day)", selected: draft.monthDays.contains(day)) { toggle(day, in: &draft.monthDays) } }
                    }
                    HStack {
                        Button(L(.monthlyReset)) { draft.monthDays = [] }
                        Button(L(.monthlyInvert)) { draft.monthDays = (1...31).filter { !draft.monthDays.contains($0) } }
                    }.font(.caption)
                    Text(L(.monthlyMissingDayHint))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if draft.kind == .deadline && !availableRhythms.contains(draft.rhythm) {
                Text(L(.editorLegacyRepeatHint))
                    .font(.caption).foregroundStyle(.secondary)
                Button(L(.actionDisableRepeat)) { draft.rhythm = .once }
            }
            if draft.kind == .deadline && [.monthly, .yearly].contains(draft.rhythm) {
                Stepper(L(.editorRepeatInterval, draft.interval, draft.rhythm.intervalUnit(draft.interval)), value: $draft.interval, in: 1...365)
            }
            if draft.kind == .todo {
                Toggle(L(.editorSetDueDate), isOn: Binding(get: { draft.due != nil }, set: { enabled in draft.due = enabled ? (draft.due ?? Date()) : nil }))
                    .toggleStyle(.checkbox)
                if draft.due != nil {
                    LocalDateField(title: L(.editorDueDate), date: Binding(get: { draft.due ?? Date() }, set: { draft.due = $0 }))
                }
            } else {
                LocalDateField(title: draft.kind == .fixed ? L(.editorStartDate) : draft.rhythm == .once ? L(.editorDueDate) : L(.editorFirstDueDate), date: $draft.start)
            }
            Text(draft.kind == .todo ? L(.editorTodoHint) : draft.kind == .fixed ? L(.editorRoutineHint) : L(.editorDeadlineHint))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if isExisting { Text(L(.editorScheduleChangeHint)) .font(.caption2).foregroundStyle(.secondary) }
            if let validation { Text(validation.errorDescription ?? "").font(.caption).foregroundStyle(.red) }
            HStack {
                if isExisting {
                    Button(L(.actionDeletePlan), role: .destructive) { confirmingDeletion = true }
                        .disabled(store.readOnly)
                        .confirmationDialog(L(.actionDeletePlan), isPresented: $confirmingDeletion, titleVisibility: .visible) {
                            Button(L(.actionDeletePlansRecords), role: .destructive) {
                                if store.deletePlans([draft.id]) { dismiss() }
                                else { validation = store.issue }
                            }
                            Button(L(.actionCancel), role: .cancel) {}
                        } message: { Text(L(.plansDeleteMessage)) }
                }
                Spacer(); Button(L(.actionCancel)) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L(.actionSavePlan)) {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if draft.kind != .todo { draft.todoPriority = nil }
                    guard availableRhythms.contains(draft.rhythm) else { validation = .invalid(.validationDeadlineRhythm); return }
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
    private func toggle(_ n: Int, in array: inout [Int]) { if array.contains(n) { array.removeAll { $0 == n } } else { array.append(n) } }
    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity).padding(.vertical, 7).foregroundStyle(selected ? .white : .primary)
                .background(selected ? draft.kind.color : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6)) }
            .buttonStyle(.plain).accessibilityValue(selected ? L(.commonSelected) : L(.commonUnselected))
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
                    Text(plan.ruleText + L(.statisticsTitleSuffix)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L(.actionClose)) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 12) {
                metric(L(.historyTotal), records.filter { $0.value.completedAt != nil }.count)
                metric(L(.statisticsLastThirtyDays), records.filter { record in
                    guard let completed = record.value.completedAt else { return false }
                    return completed >= store.planner.calendar.date(byAdding: .day, value: -29, to: store.planDate)!
                }.count)
                metric(L(.statisticsSkips), records.filter { $0.value.skippedOn != nil && $0.value.completedAt == nil }.count)
            }
            Text(L(.statisticsLastSevenDays)).font(.headline)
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
            Text(L(.statisticsRecords)).font(.headline)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if records.isEmpty { Text(L(.statisticsEmpty)).foregroundStyle(.secondary).padding(.vertical, 24) }
                    ForEach(records, id: \.key) { record in
                        HStack(alignment: .top) {
                            Text(record.key.hasSuffix("/once") ? L(.taskKindTodo) : String(record.key.suffix(10))).monospacedDigit()
                            Spacer()
                            if let completed = record.value.completedAt {
                                VStack(alignment: .trailing, spacing: 3) {
                                    Label(L(.commonCompleted), systemImage: "checkmark.circle.fill").foregroundStyle(plan.kind.color)
                                    Text(displayDate(completed, time: true)).font(.caption2).foregroundStyle(.secondary)
                                }
                            } else if let skipped = record.value.skippedOn {
                                Text(L(.statisticsSkippedOn , skipped)).foregroundStyle(.secondary)
                            } else { Text(L(.commonPending)).foregroundStyle(.secondary) }
                        }.font(.callout)
                            .contextMenu {
                                if record.value.completedAt != nil {
                                    Button(L(.actionReactivate)) {
                                        store.update(Occurrence(plan: plan, date: plan.due ?? plan.start, entry: record.value, id: record.key), action: "reactivate")
                                    }
                                }
                            }
                    }
                }
            }
            Text(L(.statisticsCountingHint))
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
