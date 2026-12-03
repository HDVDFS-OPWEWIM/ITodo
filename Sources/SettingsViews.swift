import SwiftUI

enum SettingsTab: Hashable {
    case general, quickList, workday
}

@MainActor final class SettingsNavigation: ObservableObject {
    @Published var tab = SettingsTab.general
}

struct AppSettingsView: View {
    @ObservedObject var store: PlanStore
    @ObservedObject var navigation: SettingsNavigation
    let close: () -> Void

    var body: some View {
        TabView(selection: $navigation.tab) {
            settingsForm {
                Picker(L(.menuLanguage), selection: preference(\.language)) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker(L(.menuAppearance), selection: preference(\.theme)) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            .tabItem { Label(L(.settingsGeneral), systemImage: "gearshape") }
            .tag(SettingsTab.general)

            settingsForm {
                Toggle(L(.settingsKeepPanelOnTop), isOn: preference(\.pinned))
                Toggle(L(.menuShowPanelNotes), isOn: preference(\.showPanelNotes))
            }
            .toggleStyle(.checkbox)
            .tabItem { Label(L(.settingsQuickList), systemImage: "list.bullet") }
            .tag(SettingsTab.quickList)

            WorkdaySettingsView(store: store, close: close)
                .tabItem { Label(L(.settingsWorkday), systemImage: "calendar.badge.clock") }
                .tag(SettingsTab.workday)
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

    private func settingsForm(@ViewBuilder fields: () -> some View) -> some View {
        Form { fields() }
            .formStyle(.grouped)
            .disabled(store.readOnly)
    }

    private func preference<Value>(_ key: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { store.db.preferences[keyPath: key] },
            set: { value in store.preferences { $0[keyPath: key] = value } }
        )
    }
}
