import SwiftUI
import AppKit

private enum WorkdayTestResult {
    case success(String, Bool)
    case failure(Error)
    var text: String {
        switch self {
        case .success(let date, let isWorkday): return L("{0}：{1}", date, isWorkday ? L("工作日") : L("休息日"))
        case .failure(let error): return L("测试失败：{0}", Localization.errorDescription(error))
        }
    }
}

struct WorkdaySettingsView: View {
    @ObservedObject var store: PlanStore
    let close: () -> Void
    @State private var hour: Int
    @State private var settings: WorkdaySettings
    @State private var validation: DataIssue?
    @State private var testing = false
    @State private var testResult: WorkdayTestResult?
    @State private var testTask: Task<Void, Never>?
    init(store: PlanStore, close: @escaping () -> Void) {
        self.store = store; self.close = close
        _hour = State(initialValue: store.db.preferences.dayStartHour)
        _settings = State(initialValue: store.db.preferences.workday)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Label(L("每日切换与工作日"), systemImage: "calendar.badge.clock").font(.title2.bold()); Spacer() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(L("每日切换时间"))
                        Picker(L("每日切换时间"), selection: $hour) {
                            ForEach(0...6, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                        }.labelsHidden().frame(width: 130)
                    }
                    Text(L("切换前仍属于前一天；固定任务、今天放弃及工作日同步使用同一日期。"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Toggle(L("启用自定义工作日渠道"), isOn: $settings.enabled)
                    Text(L("仅保存在本机，不随计划配置导出。无计划时不执行同步。"))
                        .font(.caption).foregroundStyle(.secondary)
                    if settings.enabled {
                        Picker(L("获取方式"), selection: $settings.source) {
                            Text("HTTP").tag(WorkdaySource.http)
                            Text(L("本地 shell 脚本")).tag(WorkdaySource.shell)
                        }.pickerStyle(.segmented).id(store.db.preferences.language)
                        if settings.source == .http {
                            HStack {
                                Picker(L("请求方法"), selection: $settings.method) { Text("GET").tag("GET"); Text("POST").tag("POST") }.frame(width: 120)
                                TextField("https://example.com/workday?date={date}", text: $settings.url).textFieldStyle(.roundedBorder)
                            }
                            Text(L("Headers（JSON 对象）")).font(.caption)
                            codeEditor($settings.headers, height: 70)
                            if settings.method == "POST" {
                                Text(L("请求正文")).font(.caption)
                                codeEditor($settings.body, height: 70)
                            }
                            Text(L("地址、Headers 和 Body 支持 {date}、{timezone}。"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            HStack {
                                TextField(L("脚本绝对路径"), text: $settings.scriptPath).textFieldStyle(.roundedBorder)
                                Button(L("选择文件…")) {
                                    let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                                    panel.title = L("选择工作日脚本"); panel.prompt = L("选择")
                                    if panel.runModal() == .OK { settings.scriptPath = panel.url?.path ?? "" }
                                }
                            }
                            Text(L("由 /bin/zsh 执行文件，参数为日期、时区；也可读取 IPLAN_DATE、IPLAN_TIME_ZONE。标准输出仅返回 JSON。"))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(L("统一返回格式")).font(.headline)
                        Text("{\"isWorkday\":true}  /  {\"isWorkday\":false}")
                            .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        Text(L("只需返回 isWorkday：true 为工作日，false 为休息日。date 可省略，提供时须与请求日期一致。"))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text(L("每次最多 8 秒，共尝试 3 次；失败后两个窗口均需手动确认当日工作状态。"))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(testing ? L("测试中…") : L("测试当前配置")) { test() }.disabled(testing)
                            if testing { ProgressView().controlSize(.small) }
                        }
                        if let testResult { Text(testResult.text).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    } else {
                        Text(L("关闭后，自定义工作日按周一至周五计算；已有 AB 周任务继续隔周轮替。"))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let decision = store.workdayDecision {
                        Text(L("当前计划日 {0}：{1}（{2}）", decision.date, decision.isWorkday ? L("工作日") : L("休息日"), decision.manual ? L("手动确认") : L("渠道结果"))).font(.caption).foregroundStyle(.secondary)
                    }
                    if let validation { Text(validation.errorDescription ?? "").font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                }.padding(.trailing, 8)
            }
            Divider()
            HStack {
                Spacer()
                Button(L("取消")) { testTask?.cancel(); close() }.keyboardShortcut(.cancelAction)
                Button(L("保存设置")) {
                    validation = settings.validationKey.map { .invalid($0) }
                    guard validation == nil else { return }
                    if store.saveWorkdaySettings(hour: hour, settings: settings) { testTask?.cancel(); close() }
                    else { validation = store.issue }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(store.readOnly)
            }
        }.padding(24).frame(width: Localization.isEnglish ? 660 : 600, height: 680)
            .environment(\.locale, Localization.locale)
            .background(Color(nsColor: .windowBackgroundColor))
            .onDisappear { testTask?.cancel() }
    }
    private func codeEditor(_ binding: Binding<String>, height: CGFloat) -> some View {
        TextEditor(text: binding).font(.system(size: 12, design: .monospaced)).frame(height: height)
            .overlay { RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.2)) }
    }
    private func test() {
        var draft = settings; draft.enabled = true
        if let key = draft.validationKey { validation = .invalid(key); return }
        validation = nil; testing = true; testResult = nil
        let planner = Planner(dayStartHour: hour)
        let date = planner.planningKey(Date()), zone = planner.calendar.timeZone.identifier
        testTask = Task {
            defer { testing = false }
            do {
                let result = try await WorkdayClient.fetch(draft, date: date, timeZone: zone)
                guard !Task.isCancelled else { return }
                testResult = .success(date, result.isWorkday)
            } catch { if !Task.isCancelled { testResult = .failure(error) } }
        }
    }
}

struct WorkdayGateView: View {
    @ObservedObject var store: PlanStore
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(0.97)
            VStack(spacing: 16) {
                Image(systemName: "calendar.badge.clock").font(.system(size: 30)).foregroundStyle(Color.accentColor)
                Text(store.workdayState == .needsConfirmation ? L("请确认今日是否为工作日") : L("正在获取今日工作日状态"))
                    .font(.headline).multilineTextAlignment(.center)
                Text(displayDate(store.planDate)).font(.callout).foregroundStyle(.secondary)
                if store.workdayState == .needsConfirmation {
                    Text(L("渠道多次尝试仍失败。确认后生成今日清单，结果会保存到本次计划日结束。"))
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let error = store.workdayFailure { Text(error).font(.caption2).foregroundStyle(.secondary).lineLimit(3) }
                    HStack(spacing: 14) {
                        Button(L("今天是休息日")) { store.confirmWorkday(false) }.buttonStyle(.bordered)
                        Button(L("今天是工作日")) { store.confirmWorkday(true) }.buttonStyle(.borderedProminent)
                    }
                    Button(L("重新获取")) { store.reconcileWorkday(force: true) }.font(.caption)
                } else {
                    ProgressView().controlSize(.small)
                    if case .syncing(let attempt) = store.workdayState { Text(L("第 {0} / 3 次尝试", attempt)).font(.caption).foregroundStyle(.secondary) }
                }
                Button(L("打开设置")) { store.openSettings?() }.font(.caption)
            }.padding(24).frame(maxWidth: 400)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
    }
}
