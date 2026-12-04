import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var store: PlanStore!
    var window: NSWindow!
    var panel: NSPanel!
    var statusItem: NSStatusItem!
    var timer: Timer?
    var dayTimer: Timer?
    var settingsWindow: NSWindow?
    let navigation = WindowNavigation()
    var monitor: Any?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if !CommandLine.arguments.contains("--isolated") {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.iplan.desktop").filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if let other = others.first { other.activate(options: [.activateIgnoringOtherApps]); NSApp.terminate(nil); return }
        }
        let override = ProcessInfo.processInfo.environment["IPLAN_DATA_DIR"]
        let directory = override.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("IPlan")
        let preview = CommandLine.arguments.first { $0.hasPrefix("--preview=") }?.replacingOccurrences(of: "--preview=", with: "") ?? "today"
        let smoke = CommandLine.arguments.contains("--smoke-test") && CommandLine.arguments.contains("--isolated") && override != nil
        if smoke {
            store = PlanStore(url: directory.appendingPathComponent("plans.json"), workdayFetcher: { _,_,_ in throw DataIssue.invalid(.errorWorkdayUnavailable) }, retryDelays: [0,0])
        } else { store = PlanStore(url: directory.appendingPathComponent("plans.json")) }
        if smoke { store.preferences { $0.language = CommandLine.arguments.contains("--english") ? .en : .zh } }
        if smoke && preview == "panel-empty" { store.commit(Database()); store.preferences { $0.language = CommandLine.arguments.contains("--english") ? .en : .zh } }
        if smoke && preview == "stats-cleared" { store.clearCompletionLogs() }
        if smoke && ["workday-settings", "workday-shell", "workday-gate", "panel-gate", "editor-workday", "editor-custom", "editor-ab-sunday", "editor-week-modes"].contains(preview) {
            store.preferences {
                $0.dayStartHour = 3; $0.workday.enabled = true
                $0.workday.url = "https://example.com/workday?date={date}&tz={timezone}"
                if preview == "workday-shell" { $0.workday.source = .shell; $0.workday.scriptPath = "/path/to/workday.sh" }
            }
            if ["editor-workday", "editor-custom", "editor-ab-sunday", "editor-week-modes"].contains(preview) { store.confirmWorkday(true) }
        }
        if smoke { NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--light") ? .aqua : .darkAqua) }
        buildMenus()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 710), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = L(.appWindowTitle); window.isReleasedWhenClosed = false; window.delegate = self
        window.minSize = NSSize(width: 740, height: 640); window.center()
        navigation.mainPage = smoke && ["plans", "plans-batch"].contains(preview) ? .plans : smoke && ["stats", "stats-cleared"].contains(preview) ? .stats : .today
        var initialEditor: Plan?
        if smoke && preview.hasPrefix("editor") {
            var draft = Plan(title: L(.sampleLearnWords), rhythm: .weekly, weekdays: [3, 5])
            if preview == "editor-month" { draft.title = L(.sampleCommunityEvent); draft.rhythm = .monthly; draft.monthDays = [1, 10, 12] }
            if preview == "editor-todo" || preview == "editor-todo-due" { draft.title = L(.sampleOrganizeBookshelf); draft.kind = .todo; draft.rhythm = .once; draft.due = preview == "editor-todo-due" ? Date() : nil }
            if preview == "editor-once" { draft.title = L(.sampleSubmitDocuments); draft.kind = .deadline; draft.rhythm = .once }
            if preview == "editor-deadline" { draft.title = L(.samplePayRent); draft.kind = .deadline; draft.rhythm = .monthly }
            if preview == "editor-workday" { draft.weeklyMode = .abWeekendOff; draft.weekAnchor = store.planner.key(store.planner.monday(of: store.planDate)) }
            if preview == "editor-custom" { draft.weeklyMode = .customWorkday }
            if preview == "editor-ab-sunday" { draft.weeklyMode = .abSundayOff; draft.weekAnchor = store.planner.key(store.planner.monday(of: store.planDate)) }
            initialEditor = draft
        }
        window.contentView = NSHostingView(rootView: RootView(
            store: store, windowNavigation: navigation, initialEditor: initialEditor,
            initialStatistics: smoke && preview == "plan-stats" ? store.db.plans.first : nil,
            initialFilter: smoke && preview == "todos" ? .todo : nil, initialSelecting: smoke && preview == "plans-batch",
            showSettings: { [weak self] in self?.showSettings() }, showMain: { [weak self] in self?.showMain() }
        ))
        if !CommandLine.arguments.contains("--isolated") { window.setFrameAutosaveName("IPlanMain") }
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 570), styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        panel.title = L(.tabsToday); panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.minSize = NSSize(width: 380, height: 520); panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RootView(store: store, windowNavigation: navigation, compact: true, showMain: { [weak self] in self?.showMain() }))
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self; statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        store.onChange = { [weak self] in self?.synchronize() }; store.openSettings = { [weak self] in self?.showWorkdaySettings() }; synchronize()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.store.refresh() } }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(wake), name: NSNotification.Name.NSCalendarDayChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(wake), name: NSNotification.Name.NSSystemTimeZoneDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sheetWillBegin(_:)), name: NSWindow.willBeginSheetNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sheetBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.dismissPanelIfNeeded() }
        }
        if smoke {
            if ["panel", "panel-empty", "panel-gate"].contains(preview) {
                store.preferences { $0.pinned = true }
                showPanel()
            } else { showMain() }
            if preview == "workday-settings" || preview == "workday-shell" { showWorkdaySettings() }
            if preview == "cleanup-dialog" { store.makeClearCompletionAlert().beginSheetModal(for: window) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.captureSmoke() }
        } else { showMain(); store.reconcileWorkday() }
    }
    func synchronize() {
        if !CommandLine.arguments.contains("--smoke-test") { applyTheme() }
        statusItem?.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: L(.appAccessibilityLabel))
        statusItem?.button?.title = " \(store.pending.count)"
        statusItem?.button?.toolTip = L(.appStatusTooltip , store.pending.count)
        window?.title = L(.appWindowTitle); panel?.title = L(.tabsToday); settingsWindow?.title = L(.settingsTitle)
        buildMenus()
        panel?.level = store.db.preferences.pinned ? .floating : .normal
        scheduleDayBoundary()
    }
    func scheduleDayBoundary() {
        guard store != nil else { return }
        let next = store.planner.nextBoundary(after: Date())
        if dayTimer?.isValid == true && dayTimer?.fireDate == next { return }
        dayTimer?.invalidate()
        dayTimer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.store.refresh(); self?.scheduleDayBoundary() }
        }
        if let dayTimer { RunLoop.main.add(dayTimer, forMode: .common) }
    }
    @objc func showSettings() { presentSettings() }
    @objc func showWorkdaySettings() { presentSettings(tab: .workday) }
    private func presentSettings(tab: SettingsTab? = nil) {
        if let tab { navigation.settingsTab = tab }
        if settingsWindow?.isVisible != true {
            if tab == nil { navigation.settingsTab = .general }
            let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 690),
                                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
            settings.title = L(.settingsTitle)
            settings.isReleasedWhenClosed = false
            settings.delegate = self
            settings.contentView = NSHostingView(rootView: AppSettingsView(
                store: store, navigation: navigation,
                showHistory: { [weak self] in self?.showHistoryFromSettings() },
                close: { [weak settings] in settings?.performClose(nil) }
            ))
            settings.center()
            settingsWindow = settings
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    private func showHistoryFromSettings() {
        settingsWindow?.performClose(nil)
        navigation.mainPage = .stats
        showMain()
    }
    @objc func retryWorkday() { store.refresh(); store.reconcileWorkday(force: true) }
    func applyTheme() {
        switch store.db.preferences.theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
    @objc nonisolated func wake() {
        // Selector notifications can arrive on the posting thread, including at midnight.
        Task { @MainActor [weak self] in self?.store.refresh() }
    }
    @objc func sheetWillBegin(_ notification: Notification) {
        // A sheet may open while another app owns keyboard focus.
        let parent = notification.object as? NSWindow
        parent?.attachedSheet?.preventsApplicationTerminationWhenModal = false
        DispatchQueue.main.async { parent?.attachedSheet?.preventsApplicationTerminationWhenModal = false }
    }
    @objc func sheetBecameKey(_ notification: Notification) {
        // Forms save only on the explicit Save action; quitting may discard an unsaved draft.
        if let sheet = notification.object as? NSWindow, sheet.isSheet { sheet.preventsApplicationTerminationWhenModal = false }
    }
    @objc func showMain() {
        panel?.orderOut(nil); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil); store.refresh()
    }
    @objc func showPanel() {
        store.refresh()
        if let button = statusItem.button, let statusWindow = button.window {
            let rect = statusWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let screen = statusWindow.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
            panel.setFrameOrigin(NSPoint(x: max(screen.minX, min(rect.maxX - panel.frame.width, screen.maxX - panel.frame.width)), y: screen.maxY - panel.frame.height - 5))
        }
        NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil)
    }
    @objc func statusClicked(_ sender: Any?) {
        store.refresh()
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = makeStatusMenu()
            statusItem.menu = menu; statusItem.button?.performClick(nil); statusItem.menu = nil
        } else if panel.isVisible { panel.orderOut(nil) } else { showPanel() }
    }
    func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        addMenuAction(L(.menuOpenMainWindow), action: #selector(showMain), to: menu)
        addWorkdayAccess(to: menu)
        menu.addItem(.separator())
        addSettings(to: menu)
        let reports = NSMenuItem(title: L(.menuExportCompletions), action: nil, keyEquivalent: "")
        let periods = NSMenu()
        for period in CompletionPeriod.allCases {
            let item = NSMenuItem(title: period.title, action: #selector(exportCompletionsFromMenu(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = period.rawValue; periods.addItem(item)
        }
        reports.submenu = periods; menu.addItem(reports)
        menu.addItem(.separator())
        addMenuAction(L(.menuQuit), action: #selector(quit), to: menu)
        return menu
    }
    func addMenuAction(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self; menu.addItem(item)
    }
    func addSettings(to menu: NSMenu) {
        let configuration = NSMenuItem(title: L(.menuConfiguration), action: nil, keyEquivalent: "")
        let configMenu = NSMenu(title: L(.menuConfiguration))
        addMenuAction(L(.menuExportConfiguration), action: #selector(exportFromMenu), to: configMenu)
        addMenuAction(L(.menuImportConfiguration), action: #selector(importFromMenu), to: configMenu)
        configuration.submenu = configMenu; menu.addItem(configuration)
        let appearance = NSMenuItem(title: L(.menuAppearance), action: nil, keyEquivalent: "")
        let themes = NSMenu(title: L(.menuAppearance))
        for theme in AppTheme.allCases {
            let item = NSMenuItem(title: theme.title, action: #selector(selectTheme(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = theme.rawValue
            item.state = store.db.preferences.theme == theme ? .on : .off
            themes.addItem(item)
        }
        appearance.submenu = themes; menu.addItem(appearance)
        addQuickWindowOptions(to: menu)
        let language = NSMenuItem(title: L(.menuLanguage), action: nil, keyEquivalent: "")
        let languages = NSMenu()
        for option in AppLanguage.allCases {
            let item = NSMenuItem(title: option.title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = option.rawValue
            item.state = store.db.preferences.language == option ? .on : .off
            languages.addItem(item)
        }
        language.submenu = languages; menu.addItem(language)
    }
    private func addQuickWindowOptions(to menu: NSMenu) {
        let title = L(.settingsQuickWindow)
        let options = NSMenu(title: title)
        options.autoenablesItems = false
        let summary = NSMenuItem(title: L(.settingsShowPanelSummary), action: #selector(togglePanelSummary), keyEquivalent: "")
        summary.target = self
        summary.state = store.db.preferences.showPanelSummary ? .on : .off
        summary.isEnabled = !store.readOnly
        options.addItem(summary)
        options.addItem(.separator())
        for kind in PlanKind.allCases {
            let notes = NSMenuItem(title: L(.panelShowNotesForKind, kind.title), action: #selector(togglePanelNotes(_:)), keyEquivalent: "")
            notes.target = self
            notes.representedObject = kind.rawValue
            notes.state = store.db.preferences.panelNoteKinds.contains(kind) ? .on : .off
            notes.isEnabled = !store.readOnly
            options.addItem(notes)
        }
        let quickWindow = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        quickWindow.submenu = options
        menu.addItem(quickWindow)
    }
    @discardableResult func addWorkdayAccess(to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: L(.menuWorkdaySettings) + " · " + (store.db.preferences.workday.enabled ? L(.commonOn) : L(.commonOff)), action: #selector(showWorkdaySettings), keyEquivalent: "")
        item.target = self; item.toolTip = store.workdayMenuTitle
        menu.addItem(item)
        if store.db.preferences.workday.enabled { addMenuAction(L(.actionRefreshWorkday), action: #selector(retryWorkday), to: menu) }
        return item
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard store != nil else { return nil }
        let menu = NSMenu()
        addMenuAction(L(.menuOpenMainWindow), action: #selector(showMain), to: menu)
        addWorkdayAccess(to: menu)
        menu.addItem(.separator()); addSettings(to: menu)
        menu.addItem(.separator())
        addMenuAction(L(.menuClearLogs), action: #selector(clearCompletionsFromDock), to: menu)
        return menu
    }
    @objc func exportFromMenu() {
        NSApp.activate(ignoringOtherApps: true); store.exportConfiguration()
    }
    @objc func importFromMenu() {
        NSApp.activate(ignoringOtherApps: true); store.importConfiguration()
    }
    @objc func selectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let theme = AppTheme(rawValue: raw) else { return }
        store.preferences { $0.theme = theme }; applyTheme()
    }
    @objc func togglePanelSummary() {
        store.preferences { $0.showPanelSummary.toggle() }
    }
    @objc func togglePanelNotes(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = PlanKind(rawValue: raw) else { return }
        store.preferences { $0.setPanelNotes(!$0.panelNoteKinds.contains(kind), for: kind) }
    }
    @objc func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let language = AppLanguage(rawValue: raw) else { return }
        store.preferences { $0.language = language }
    }
    @objc func clearCompletionsFromDock() {
        NSApp.activate(ignoringOtherApps: true); store.confirmClearCompletionLogs()
    }
    @objc func exportCompletionsFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let period = CompletionPeriod(rawValue: raw) else { return }
        NSApp.activate(ignoringOtherApps: true); store.exportCompletionReport(period)
    }
    func dismissPanelIfNeeded() {
        guard panel?.attachedSheet == nil, !store.db.preferences.pinned else { return }
        panel?.orderOut(nil)
    }
    func applicationDidResignActive(_ notification: Notification) { if store != nil { dismissPanelIfNeeded() } }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        if !window.isVisible && settingsWindow?.isVisible != true { NSApp.setActivationPolicy(.accessory) }
        return false
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { if window != nil { showMain() }; return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        endSheets()
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate(); dayTimer?.invalidate(); store?.stopWorkdaySync(); WorkdayClient.cancelAllScripts(); if let monitor { NSEvent.removeMonitor(monitor) }
    }
    @objc func quit() { NSApp.terminate(nil) }
    func buildMenus() {
        let main = NSMenu()
        let app = NSMenu(); app.addItem(withTitle: L(.menuAbout), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        let preferences = NSMenuItem(title: L(.menuSettings), action: #selector(showSettings), keyEquivalent: ",")
        preferences.target = self
        app.addItem(preferences)
        addWorkdayAccess(to: app)
        addSettings(to: app)
        app.addItem(.separator()); app.addItem(withTitle: L(.menuQuit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem(); appItem.submenu = app; main.addItem(appItem)
        let edit = NSMenu(title: L(.actionEdit))
        for (title, action, key) in [(L(.actionUndo), Selector(("undo:")), "z"), (L(.actionCut), #selector(NSText.cut(_:)), "x"), (L(.actionCopy), #selector(NSText.copy(_:)), "c"), (L(.actionPaste), #selector(NSText.paste(_:)), "v"), (L(.actionSelectAll), #selector(NSText.selectAll(_:)), "a")] { edit.addItem(withTitle: title, action: action, keyEquivalent: key) }
        let editItem = NSMenuItem(); editItem.submenu = edit; main.addItem(editItem)
        let windows = NSMenu(title: L(.menuWindow)); windows.addItem(withTitle: L(.menuCloseWindow), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowsItem = NSMenuItem(); windowsItem.submenu = windows; main.addItem(windowsItem)
        NSApp.mainMenu = main
    }
    func captureSmoke() {
        guard let path = ProcessInfo.processInfo.environment["IPLAN_SMOKE_OUTPUT"] else { NSApp.terminate(nil); return }
        let source = settingsWindow?.isVisible == true ? settingsWindow! : panel.isVisible ? panel! : window.attachedSheet ?? window!
        if source.isSheet {
            guard !source.preventsApplicationTerminationWhenModal else { fputs("FAIL: editor blocks application termination\n", stderr); exit(1) }
            var checks = ["editor allows normal application termination"]
            func dateFields(in view: NSView) -> [NSDatePicker] {
                (view as? NSDatePicker).map { [$0] } ?? view.subviews.flatMap { dateFields(in: $0) }
            }
            let fields = dateFields(in: source.contentView!)
            let preview = CommandLine.arguments.first { $0.hasPrefix("--preview=") } ?? ""
            if preview.contains("editor-") && preview != "--preview=editor-todo" {
                guard !fields.isEmpty && fields.allSatisfy({ $0.locale?.identifier == Localization.locale.identifier }) else {
                    fputs("FAIL: date field does not use selected language locale\n", stderr); exit(1)
                }
                checks.append("native date field uses selected language locale")
            }
            let data = try? JSONSerialization.data(withJSONObject: ["passed": checks.count, "checks": checks], options: [.prettyPrinted])
            try? data?.write(to: URL(fileURLWithPath: path + ".checks.json"))
        }
        _ = captureView(source.contentView!, to: URL(fileURLWithPath: path))
        endSheets()
        if CommandLine.arguments.contains("--ui-checks") {
            Task {
                let refreshed = await verifyBackgroundDayChange()
                verifyDesktop(path: path, dayChangeRefreshed: refreshed)
                NSApp.terminate(nil)
            }
        } else { NSApp.terminate(nil) }
    }
    func captureView(_ view: NSView, to url: URL) -> Bool {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        do { try data.write(to: url); return true } catch { return false }
    }
    func endSheets() {
        for parent in [window, panel] {
            if let sheet = parent?.attachedSheet {
                sheet.preventsApplicationTerminationWhenModal = false
                parent?.endSheet(sheet); sheet.orderOut(nil)
            }
        }
    }
    private func verifyBackgroundDayChange() async -> Bool {
        let syncMenus = store.onChange
        var refreshed = false
        store.onChange = {
            dispatchPrecondition(condition: .onQueue(.main))
            syncMenus?()
            refreshed = true
        }
        DispatchQueue.global().async {
            NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        }
        let refreshDeadline = Date().addingTimeInterval(3)
        while !refreshed && Date() < refreshDeadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        store.onChange = syncMenus
        return refreshed
    }
    func verifyDesktop(path: String, dayChangeRefreshed: Bool) {
        var checks: [String] = []
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fputs("FAIL: \(label)\n", stderr); exit(1) }
            checks.append(label)
        }
        let original = store.db
        check(dayChangeRefreshed, "background calendar day notification refreshes menus on main")
        check(statusItem.button?.title == " \(store.pending.count)", "status count synchronized")
        let menu = makeStatusMenu()
        let configuration = menu.items.first { $0.title == L(.menuConfiguration) }?.submenu
        check(configuration?.items.first { $0.title == L(.menuExportConfiguration) }?.action == #selector(exportFromMenu), "configuration submenu exports plan definitions")
        check(configuration?.items.first { $0.title == L(.menuImportConfiguration) }?.action == #selector(importFromMenu), "configuration submenu applies JSON configuration")
        check(!menu.items.contains { $0.title == L(.menuOpenPanel) }, "redundant panel menu entry removed")
        func containsTask(_ menu: NSMenu) -> Bool {
            menu.items.contains { item in
                store.items.contains { item.representedObject as? String == $0.id } || item.submenu.map(containsTask) == true
            }
        }
        check(!containsTask(menu), "status menu omits task list")
        let dock = applicationDockMenu(NSApp)!
        check(!containsTask(dock), "Dock menu omits task list")
        check(!menu.items.contains { $0.action == #selector(clearCompletionsFromDock) }, "log cleanup absent from status menu")
        check(dock.items.contains { $0.action == #selector(clearCompletionsFromDock) }, "log cleanup only in Dock menu")
        let reports = menu.items.first { $0.title == L(.menuExportCompletions) }?.submenu
        check(reports?.items.count == CompletionPeriod.allCases.count, "completion export offers six calendar periods")
        check(reports?.items.allSatisfy { $0.action == #selector(exportCompletionsFromMenu(_:)) && CompletionPeriod(rawValue: $0.representedObject as? String ?? "") != nil } == true, "completion export period action bindings")
        check(!dock.items.contains { $0.title == L(.menuExportCompletions) }, "completion export absent from Dock menu")
        let statusSettings = menu.items.first { $0.action == #selector(showWorkdaySettings) }
        check(statusSettings != nil, "status menu directly opens workday settings")
        check(dock.items.contains { $0.action == #selector(showWorkdaySettings) && $0.toolTip == store.workdayMenuTitle }, "Dock directly shows workday settings and source status")
        let appMenu = NSApp.mainMenu!.items.first!.submenu!
        let appSettings = appMenu.items.first { $0.action == #selector(showSettings) && $0.keyEquivalent == "," }
        check(appSettings?.title == L(.menuSettings), "application menu offers settings with Command comma")
        check(appMenu.items.contains { $0.title == L(.menuConfiguration) }, "configuration is accessible in application menu")
        check(appSettings.map { NSApp.sendAction(#selector(showSettings), to: $0.target, from: $0) } == true
            && settingsWindow?.isVisible == true && navigation.settingsTab == .general, "application menu opens general settings")
        let openedSettings = settingsWindow
        check(NSApp.sendAction(statusSettings!.action!, to: statusSettings!.target, from: statusSettings), "status settings action dispatch")
        check(settingsWindow === openedSettings && navigation.settingsTab == .workday, "workday shortcut selects its tab in the open settings window")
        settingsWindow?.performClose(nil)
        check(settingsWindow?.isVisible == false && window.isVisible, "closing settings retains main window")
        store.preferences { $0.dayStartHour = 3 }
        check(dayTimer?.isValid == true && Calendar.current.component(.hour, from: dayTimer!.fireDate) == 3, "daily job schedules configured rollover hour")
        let warning = store.makeClearCompletionAlert()
        check(warning.alertStyle == .warning && warning.informativeText == L(.cleanupMessage), "cleanup dialog explicitly warns that all statistics disappear")
        check(warning.buttons.first?.title == L(.actionCancel), "cleanup dialog defaults to cancellation")
        store.preferences { $0.pinned = false }
        showPanel(); check(panel.isVisible, "menu panel opens")
        dismissPanelIfNeeded(); check(!panel.isVisible, "transient panel dismisses")
        store.preferences { $0.pinned = true }
        showPanel(); dismissPanelIfNeeded(); check(panel.isVisible && panel.level == .floating, "pin keeps panel visible and floating")
        store.preferences { $0.pinned = false }
        dismissPanelIfNeeded(); check(!panel.isVisible && panel.level == .normal, "unpin restores auto-hide and normal level")
        for theme in AppTheme.allCases {
            let themes = makeStatusMenu().items.first { $0.title == L(.menuAppearance) }!.submenu!
            check(themes.items.filter { $0.action == #selector(selectTheme(_:)) }.count == AppTheme.allCases.count
                && themes.items.allSatisfy { $0.submenu == nil }, "appearance offers all themes at one submenu level")
            let choice = themes.items.first { ($0.representedObject as? String) == theme.rawValue }!
            check(NSApp.sendAction(choice.action!, to: choice.target, from: choice), "appearance action dispatch: " + theme.rawValue)
            check(store.db.preferences.theme == theme, "appearance selection persisted: " + theme.rawValue)
            let dockThemes = applicationDockMenu(NSApp)!.items.first { $0.title == L(.menuAppearance) }!.submenu!
            let activeThemes = dockThemes.items.filter { $0.action == #selector(selectTheme(_:)) && $0.state == .on }
            check(activeThemes.count == 1 && activeThemes.first?.representedObject as? String == theme.rawValue, "Dock appearance checkmark synchronized")
            let expected: NSAppearance.Name? = theme == .system ? nil : theme == .light ? .aqua : .darkAqua
            check(NSApp.appearance?.name == expected, "theme applied: " + theme.rawValue)
        }
        for enabled in [true, false] {
            let quickWindow = makeStatusMenu().items.first { $0.title == L(.settingsQuickWindow) }?.submenu
            let notes = quickWindow?.items.first { $0.action == #selector(togglePanelNotes(_:)) && $0.representedObject as? String == PlanKind.fixed.rawValue }
            check(notes?.state == (enabled ? .on : .off), "fixed notes menu reflects preference: \(enabled)")
            check(notes.map { NSApp.sendAction(#selector(togglePanelNotes(_:)), to: $0.target, from: $0) } == true
                && store.db.preferences.panelNoteKinds.contains(.fixed) != enabled
                && store.db.preferences.panelNoteKinds.contains(.todo), "fixed notes toggle leaves general task notes visible")
        }
        for language in AppLanguage.allCases {
            let languages = makeStatusMenu().items.first { $0.title == L(.menuLanguage) }!.submenu!
            let choice = languages.items.first { ($0.representedObject as? String) == language.rawValue }!
            check(NSApp.sendAction(choice.action!, to: choice.target, from: choice), "language action dispatch: " + language.rawValue)
            check(store.db.preferences.language == language && Localization.language == language, "language persisted and applied: " + language.rawValue)
            let dockLanguages = applicationDockMenu(NSApp)!.items.first { $0.title == L(.menuLanguage) }!.submenu!
            check(dockLanguages.items.filter { $0.state == .on }.count == 1 && dockLanguages.items.first { $0.state == .on }?.representedObject as? String == language.rawValue, "Dock language checkmark synchronized")
            check(window.title == L(.appWindowTitle) && panel.title == L(.tabsToday), "window titles translated")
        }
        // Inspect the actual native segments after live language changes, not just
        // the translation table or window titles. Stable IDs can cache old labels.
        func segments(in view: NSView) -> [NSSegmentedControl] {
            (view as? NSSegmentedControl).map { [$0] } ?? view.subviews.flatMap { segments(in: $0) }
        }
        func settleViews() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        for language in [AppLanguage.zh, .en, .zh] {
            store.preferences { $0.language = language }
            settleViews()
            let controls = segments(in: window.contentView!)
            let tabs = controls.first { $0.segmentCount == 3 }
            let filter = controls.first { $0.segmentCount == 4 }
            check(tabs != nil && (0..<3).map { tabs!.label(forSegment: $0) ?? "" } == Page.allCases.map(\.title), "live page tab labels: " + language.rawValue)
            check(filter != nil && (0..<4).map { filter!.label(forSegment: $0) ?? "" } == [L(.taskFilterAll)] + PlanKind.allCases.map(\.title), "live task filter labels: " + language.rawValue)
            check(tabs?.selectedSegment == 0, "language change preserves selected page")
            if language == .en { check(filter?.selectedSegment == 3, "language change preserves selected task type") }
            filter?.selectedSegment = 3
            if let filter, let action = filter.action { NSApp.sendAction(action, to: filter.target, from: filter) }
        }
        let formWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 680), styleMask: [.titled], backing: .buffered, defer: false)
        let draft = Plan(title: "", rhythm: .weekly, weekdays: [3, 5])
        let editorView = NSHostingView(rootView: PlanEditor(store: store, initial: draft))
        formWindow.contentView = editorView; formWindow.makeKeyAndOrderFront(nil)
        func textFields(in view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { textFields(in: $0) }
        }
        let unsavedNote = "Unsaved note"
        for language in [AppLanguage.zh, .en, .zh] {
            store.preferences { $0.language = language }; settleViews(); editorView.layoutSubtreeIfNeeded()
            let noteField = textFields(in: editorView).first { $0.placeholderString == L(.editorNotePlaceholder) }
            if language == .en { check(noteField?.stringValue == unsavedNote, "language change retains unsaved editor text") }
            if let noteField {
                noteField.stringValue = unsavedNote
                noteField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: noteField))
            }
            let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: formWindow.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            check(formWindow.performKeyEquivalent(with: enter), "localized editor Save keyboard action: " + language.rawValue)
            settleViews(); editorView.layoutSubtreeIfNeeded()
            let capture = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("editor-validation-" + language.rawValue + ".png")
            check(captureView(editorView, to: capture), "inline validation screenshot: " + language.rawValue)
            let editorSegments = segments(in: editorView)
            check(editorSegments.contains { control in
                (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" } == [L(.taskKindTodo), L(.taskKindFixed), L(.taskKindDeadline)]
            }, "editor type tabs follow live language: " + language.rawValue)
            check(editorSegments.contains { control in
                control.selectedSegment == 1 && (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" } == [L(.rhythmDaily), L(.rhythmWeekly), L(.rhythmMonthly)]
            }, "editor preserves repeat selection")
        }
        formWindow.orderOut(nil)
        store.preferences { $0.workday.enabled = true; $0.workday.url = "" }
        let settingsView = NSHostingView(rootView: WorkdaySettingsView(store: store, draft: WorkdaySettingsDraft(store: store)))
        formWindow.contentView = settingsView; formWindow.makeKeyAndOrderFront(nil)
        for language in [AppLanguage.en, .zh] {
            store.preferences { $0.language = language }; settleViews(); settingsView.layoutSubtreeIfNeeded()
            check(segments(in: settingsView).contains { control in
                (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" } == ["HTTP", L(.workdayShellSource)]
            }, "workday source tabs follow live language: " + language.rawValue)
            let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: formWindow.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            check(formWindow.performKeyEquivalent(with: enter), "localized workday validation action: " + language.rawValue)
            settleViews(); settingsView.layoutSubtreeIfNeeded()
            let capture = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("workday-validation-" + language.rawValue + ".png")
            check(captureView(settingsView, to: capture), "workday validation screenshot: " + language.rawValue)
        }
        formWindow.orderOut(nil)
        store.preferences { $0.workday.source = .shell; $0.workday.scriptPath = "/path/to/workday.sh" }
        store.stopWorkdaySync()
        let failureView = NSHostingView(rootView: WorkdaySettingsView(store: store, draft: WorkdaySettingsDraft(store: store), initialTestFailure: DataIssue.shellExit(2, "error: unrecognized arguments: extra")))
        formWindow.contentView = failureView; formWindow.makeKeyAndOrderFront(nil)
        for language in [AppLanguage.en, .zh] {
            store.preferences { $0.language = language }; settleViews(); failureView.layoutSubtreeIfNeeded()
            let capture = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("workday-test-failure-" + language.rawValue + ".png")
            check(captureView(failureView, to: capture), "workday test failure screenshot: " + language.rawValue)
        }
        formWindow.orderOut(nil)
        let output = URL(fileURLWithPath: path).deletingLastPathComponent()
        func menuDescription(_ menu: NSMenu) -> [[String: Any]] {
            menu.items.filter { !$0.isSeparatorItem }.map { item in
                var value: [String: Any] = ["title": item.title]
                if let action = item.action { value["action"] = NSStringFromSelector(action) }
                if let submenu = item.submenu { value["items"] = menuDescription(submenu) }
                if !item.keyEquivalent.isEmpty { value["keyEquivalent"] = item.keyEquivalent }
                return value
            }
        }
        let menus: [String: Any] = ["status": menuDescription(makeStatusMenu()), "Dock": menuDescription(applicationDockMenu(NSApp)!), "IPlan": menuDescription(NSApp.mainMenu!.items.first!.submenu!)]
        try? JSONSerialization.data(withJSONObject: menus, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("native-menus.json"))
        do {
            try store.configurationData().write(to: output.appendingPathComponent("configuration-example.json"), options: .atomic)
            for period in CompletionPeriod.allCases {
                let report = CompletionReport(db: store.db, period: period, now: store.now)
                try report.encoded().write(to: output.appendingPathComponent("completions-\(period.rawValue)-example.json"), options: .atomic)
            }
            check(true, "configuration and six completion reports written with production encoders")
        } catch { check(false, "export encoders must produce writable JSON") }
        store.commit(original)
        check(store.db == original, "desktop test restores fixture")
        panel.orderOut(nil); window.performClose(nil)
        check(!window.isVisible, "close hides main window")
        check(!applicationShouldTerminateAfterLastWindowClosed(NSApp), "menu app remains running")
        showMain(); check(window.isVisible, "main window reopens")
        let data = try? JSONSerialization.data(withJSONObject: ["passed": checks.count, "checks": checks], options: [.prettyPrinted, .sortedKeys])
        try? data?.write(to: URL(fileURLWithPath: path + ".checks.json"))
        print("PASS: \(checks.count) native desktop checks")
    }
}

@main struct IPlanMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate(); app.delegate = delegate; app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
