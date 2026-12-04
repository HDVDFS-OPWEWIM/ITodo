import SwiftUI

enum SettingsTab: Hashable {
    case general, quickWindow, workday
}

@MainActor final class WindowNavigation: ObservableObject {
    @Published var mainPage = Page.today
    @Published var settingsTab = SettingsTab.general
}

struct AppSettingsView: View {
    @ObservedObject var store: PlanStore
    @ObservedObject var navigation: WindowNavigation
    @StateObject private var workdayDraft: WorkdaySettingsDraft
    let showHistory: () -> Void
    let close: () -> Void

    init(store: PlanStore, navigation: WindowNavigation, showHistory: @escaping () -> Void, close: @escaping () -> Void) {
        self.store = store
        self.navigation = navigation
        self.showHistory = showHistory
        self.close = close
        _workdayDraft = StateObject(wrappedValue: WorkdaySettingsDraft(store: store))
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker(L(.settingsTitle), selection: $navigation.settingsTab) {
                Text(L(.settingsGeneral)).tag(SettingsTab.general)
                Text(L(.settingsQuickWindow)).tag(SettingsTab.quickWindow)
                Text(L(.settingsWorkday)).tag(SettingsTab.workday)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 420)
            .id(store.db.preferences.language)

            Group {
                switch navigation.settingsTab {
                case .general:
                    general
                case .quickWindow:
                    Form {
                        Section {
                            Toggle(L(.settingsKeepPanelOnTop), isOn: preference(\.pinned))
                            Toggle(L(.settingsShowPanelSummary), isOn: preference(\.showPanelSummary))
                        }
                        Section(L(.settingsShowPanelNotes)) {
                            ForEach(PlanKind.allCases, id: \.self) { kind in
                                Toggle(kind.title, isOn: Binding(
                                    get: { store.db.preferences.panelNoteKinds.contains(kind) },
                                    set: { visible in store.preferences { $0.setPanelNotes(visible, for: kind) } }
                                ))
                            }
                        }
                    }
                    .formStyle(.grouped)
                    .disabled(store.readOnly)
                    .toggleStyle(.checkbox)
                case .workday:
                    WorkdaySettingsView(store: store, draft: workdayDraft)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Spacer()
                Button(L(.settingsDone), action: close)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 700, height: 690)
        .environment(\.locale, Localization.locale)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(L(.settingsTitle), isPresented: Binding(
            get: { store.error != nil },
            set: { if !$0 { store.clearError() } }
        )) {
            Button(L(.actionOk)) { store.clearError() }
        } message: { Text(store.error ?? "") }
    }

    private var general: some View {
        Form {
            Section {
                Picker(L(.menuLanguage), selection: preference(\.language)) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker(L(.menuAppearance), selection: preference(\.theme)) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            .disabled(store.readOnly)

            Section(L(.menuConfiguration)) {
                HStack(spacing: 12) {
                    Button(L(.settingsImportConfiguration), action: store.importConfiguration)
                    Button(L(.menuExportConfiguration), action: store.exportConfiguration)
                }
                .buttonStyle(.bordered)
            }

            Section(L(.settingsStatistics)) {
                HStack(spacing: 12) {
                    Button(L(.tabsHistory), action: showHistory)
                    CompletionExportMenu(export: store.exportCompletionReport)
                }
                .buttonStyle(.bordered)
            }
        }
        .formStyle(.grouped)
    }

    private func preference<Value>(_ key: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { store.db.preferences[keyPath: key] },
            set: { value in store.preferences { $0[keyPath: key] = value } }
        )
    }
}
