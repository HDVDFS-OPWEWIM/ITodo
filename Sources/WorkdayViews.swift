import SwiftUI
import AppKit

private enum WorkdayTestResult {
    case success(String, Bool)
    case failure(Error)
    var isFailure: Bool { if case .failure = self { return true }; return false }
    var text: String {
        switch self {
        case .success(let date, let isWorkday): return L(.formatDateValue, date, isWorkday ? L(.workdayWorkday) : L(.workdayRestDay))
        case .failure(let error): return L(.errorWorkdayTest, Localization.errorDescription(error))
        }
    }
}

@MainActor final class WorkdaySettingsDraft: ObservableObject {
    @Published var hour: Int
    @Published var settings: WorkdaySettings

    init(store: PlanStore) {
        hour = store.db.preferences.dayStartHour
        settings = store.db.preferences.workday
    }
}

struct WorkdaySettingsView: View {
    @ObservedObject var store: PlanStore
    @ObservedObject var draft: WorkdaySettingsDraft
    @State private var validation: DataIssue?
    @State private var testing = false
    @State private var testResult: WorkdayTestResult?
    @State private var testTask: Task<Void, Never>?
    init(store: PlanStore, draft: WorkdaySettingsDraft, initialTestFailure: Error? = nil) {
        self.store = store
        self.draft = draft
        _testResult = State(initialValue: initialTestFailure.map { .failure($0) })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Label(L(.workdayTitle), systemImage: "calendar.badge.clock").font(.title2.bold()); Spacer() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(L(.workdayRollover))
                        Picker(L(.workdayRollover), selection: $draft.hour) {
                            ForEach(0...6, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                        }.labelsHidden().frame(width: 130)
                    }
                    Text(L(.workdayRolloverHint))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Toggle(L(.workdayEnableSource), isOn: $draft.settings.enabled)
                    Text(L(.workdayLocalStorageHint))
                        .font(.caption).foregroundStyle(.secondary)
                    if draft.settings.enabled {
                        Picker(L(.workdaySource), selection: $draft.settings.source) {
                            Text("HTTP").tag(WorkdaySource.http)
                            Text(L(.workdayShellSource)).tag(WorkdaySource.shell)
                        }.pickerStyle(.segmented).id(store.db.preferences.language)
                        if draft.settings.source == .http {
                            HStack {
                                Picker(L(.workdayMethod), selection: $draft.settings.method) { Text("GET").tag("GET"); Text("POST").tag("POST") }.frame(width: 120)
                                TextField("https://example.com/workday?date={date}", text: $draft.settings.url).textFieldStyle(.roundedBorder)
                            }
                            Text(L(.workdayHeaders)).font(.caption)
                            codeEditor($draft.settings.headers, height: 70)
                            if draft.settings.method == "POST" {
                                Text(L(.workdayBody)).font(.caption)
                                codeEditor($draft.settings.body, height: 70)
                            }
                            Text(L(.workdayPlaceholdersHint))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            HStack {
                                TextField(L(.workdayScriptPath), text: $draft.settings.scriptPath).textFieldStyle(.roundedBorder)
                                Button(L(.actionChooseFile)) {
                                    let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                                    panel.title = L(.panelChooseWorkdayScript); panel.prompt = L(.actionChoose)
                                    if panel.runModal() == .OK { draft.settings.scriptPath = panel.url?.path ?? "" }
                                }
                            }
                            Text(L(.workdayShellHint))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(L(.workdayResponseFormat)).font(.headline)
                        Text("{\"isWorkday\":true}  /  {\"isWorkday\":false}")
                            .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        Text(L(.workdayResponseHint))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text(L(.workdayRetryHint))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(testing ? L(.workdayTesting) : L(.actionTestConfiguration)) { test() }.disabled(testing)
                            if testing { ProgressView().controlSize(.small) }
                        }
                        if let testResult {
                            Text(testResult.text).font(.caption)
                                .foregroundStyle(testResult.isFailure ? Color.red : Color.secondary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text(L(.weeklySourceDisabledHint))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let decision = store.workdayDecision {
                        Text(L(.workdayCurrentDecision, decision.date, decision.isWorkday ? L(.workdayWorkday) : L(.workdayRestDay), decision.manual ? L(.workdayManual) : L(.workdaySourceResult))).font(.caption).foregroundStyle(.secondary)
                    }
                    if let validation { Text(validation.errorDescription ?? "").font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                }.padding(.trailing, 8)
            }
            Divider()
            HStack {
                Button(L(.actionSaveSettings)) {
                    validation = draft.settings.validationKey.map { .invalid($0) }
                    guard validation == nil else { return }
                    if store.saveWorkdaySettings(hour: draft.hour, settings: draft.settings) {
                        testTask?.cancel()
                        draft.settings = store.db.preferences.workday
                    } else { validation = store.issue }
                }.keyboardShortcut(.defaultAction).disabled(store.readOnly)
                if draft.hour != store.db.preferences.dayStartHour || draft.settings != store.db.preferences.workday {
                    Text(L(.workdayUnsavedHint)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }.padding(24)
            .environment(\.locale, Localization.locale)
            .background(Color(nsColor: .windowBackgroundColor))
            .onDisappear { testTask?.cancel() }
    }
    private func codeEditor(_ binding: Binding<String>, height: CGFloat) -> some View {
        TextEditor(text: binding).font(.system(size: 12, design: .monospaced)).frame(height: height)
            .overlay { RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.2)) }
    }
    private func test() {
        var candidate = draft.settings; candidate.enabled = true
        if let key = candidate.validationKey { validation = .invalid(key); return }
        validation = nil; testing = true; testResult = nil
        let planner = Planner(dayStartHour: draft.hour)
        let date = planner.planningKey(Date()), zone = planner.calendar.timeZone.identifier
        testTask = Task {
            defer { testing = false }
            do {
                let result = try await WorkdayClient.fetch(candidate, date: date, timeZone: zone)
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
                Text(store.workdayState == .needsConfirmation ? L(.workdayConfirmTitle) : L(.workdayChecking))
                    .font(.headline).multilineTextAlignment(.center)
                Text(displayDate(store.planDate)).font(.callout).foregroundStyle(.secondary)
                if store.workdayState == .needsConfirmation {
                    Text(L(.workdayConfirmationHint))
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let error = store.workdayFailure { Text(error).font(.caption2).foregroundStyle(.secondary).lineLimit(3) }
                    HStack(spacing: 14) {
                        Button(L(.workdayConfirmRestDay)) { store.confirmWorkday(false) }.buttonStyle(.bordered)
                        Button(L(.workdayConfirmWorkday)) { store.confirmWorkday(true) }.buttonStyle(.borderedProminent)
                    }
                    Button(L(.actionRetry)) { store.reconcileWorkday(force: true) }.font(.caption)
                } else {
                    ProgressView().controlSize(.small)
                    if case .syncing(let attempt) = store.workdayState { Text(L(.workdayAttempt, attempt)).font(.caption).foregroundStyle(.secondary) }
                }
                Button(L(.actionOpenSettings)) { store.openSettings?() }.font(.caption)
            }.padding(24).frame(maxWidth: 400)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
    }
}
