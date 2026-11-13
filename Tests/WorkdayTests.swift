import Foundation
import AppKit

actor Probe {
    var count = 0
    let succeeds: Bool
    init(succeeds: Bool) { self.succeeds = succeeds }
    func fetch() throws -> WorkdayPayload {
        count += 1
        if succeeds { return WorkdayPayload(isWorkday: true) }
        throw DataIssue.invalid(.errorWorkdayUnavailable)
    }
}
final class FixtureHTTP: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))!
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, data) = try Self.handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type":"application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
@main struct WorkdayTests {
    @MainActor static func main() async throws {
        var checks = 0
        func check(_ value: Bool, _ label: String) { checks += 1; if !value { fputs("FAIL: \(label)\n", stderr); exit(1) } }
        func waitFor(_ predicate: () -> Bool) async {
            for _ in 0..<200 { if predicate() { return }; try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPlan-workday-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var settings = WorkdaySettings(); settings.enabled = true; settings.url = "https://example.test/workday?date={date}&tz={timezone}"
        let failedProbe = Probe(succeeds: false)
        let store = PlanStore(url: root.appendingPathComponent("failed.json"), workdayFetcher: { _,_,_ in try await failedProbe.fetch() }, retryDelays: [0,0])
        check(store.saveWorkdaySettings(hour: 3, settings: settings), "settings save")
        try? await Task.sleep(nanoseconds: 20_000_000)
        check(await failedProbe.count == 0 && !store.workdayBlocked, "enabled source never runs with zero plans")
        var custom = Plan(title: "custom", rhythm: .weekly, start: store.planDate); custom.weeklyMode = .customWorkday
        store.upsert(custom)
        check(store.workdayBlocked && store.items.isEmpty, "task list waits while workday unknown")
        await waitFor { store.workdayState == .needsConfirmation }
        check(await failedProbe.count == 3 && store.workdayState == .needsConfirmation, "three failed attempts require manual confirmation")
        store.preferences { $0.language = .en }
        check(store.workdayFailure == "Workday source is temporarily unavailable.", "existing asynchronous failure uses selected English")
        store.preferences { $0.language = .zh }
        check(store.workdayFailure == "工作日渠道暂不可用。", "existing asynchronous failure switches back to Chinese")
        store.reconcileWorkday(); store.reconcileWorkday()
        try? await Task.sleep(nanoseconds: 20_000_000)
        check(await failedProbe.count == 3, "failed date waits for user instead of retrying every refresh")
        store.confirmWorkday(true)
        check(!store.workdayBlocked && store.pending.count == 1 && store.workdayDecision?.manual == true, "manual workday releases list")
        let reloaded = PlanStore(url: root.appendingPathComponent("failed.json"), workdayFetcher: { _,_,_ in try await failedProbe.fetch() }, retryDelays: [0,0])
        reloaded.reconcileWorkday()
        check(!reloaded.workdayBlocked && reloaded.workdayDecision?.manual == true, "same-day manual confirmation survives restart")
        check(await failedProbe.count == 3, "same-date cache avoids redundant execution")
        store.now = Calendar.current.date(byAdding: .day, value: 1, to: store.now)!
        store.reconcileWorkday()
        await waitFor { store.workdayState == .needsConfirmation }
        check(await failedProbe.count == 6 && store.workdayBlocked, "new planning date performs fresh retries")
        store.confirmWorkday(false)
        check(!store.workdayBlocked && store.pending.isEmpty, "manual rest day suppresses custom routine")
        let configJSON = try JSONSerialization.jsonObject(with: store.configurationData()) as! [String: Any]
        check(configJSON["preferences"] == nil && configJSON["workdayCache"] == nil, "configuration excludes source, credentials, cutoff and decisions")
        store.preferences { $0.workday.enabled = false }
        let localWeekday = store.planner.calendar.component(.weekday, from: store.planDate)
        check(store.pending.contains { $0.plan.id == custom.id } == (2...6).contains(localWeekday), "disabling source ignores an existing manual rest-day cache")
        var off = settings; off.enabled = false
        check(store.saveWorkdaySettings(hour: 3, settings: off) && !store.workdayBlocked, "disabling source releases gate")
        let successProbe = Probe(succeeds: true)
        let success = PlanStore(url: root.appendingPathComponent("success.json"), workdayFetcher: { _,_,_ in try await successProbe.fetch() }, retryDelays: [0,0])
        success.upsert(Plan(title: "ordinary", kind: .todo, rhythm: .once))
        _ = success.saveWorkdaySettings(hour: 0, settings: settings)
        await waitFor { success.workdayState == .ready }
        check(await successProbe.count == 1 && !success.workdayBlocked && success.pending.count == 1, "successful sync resolves on first attempt")
        let oldKey = success.workdayKey
        var revised = settings; revised.url += "&revision=2"
        _ = success.saveWorkdaySettings(hour: 0, settings: revised)
        await waitFor { success.workdayState == .ready }
        let refreshedCount = await successProbe.count
        check(success.workdayKey != oldKey && refreshedCount == 2, "changing source invalidates cached result")
        let race = PlanStore(url: root.appendingPathComponent("race.json"), workdayFetcher: { _,_,_ in
            try? await Task.sleep(nanoseconds: 100_000_000)
            return WorkdayPayload(isWorkday: false)
        }, retryDelays: [0,0])
        race.upsert(custom); _ = race.saveWorkdaySettings(hour: 0, settings: settings)
        race.confirmWorkday(true)
        try? await Task.sleep(nanoseconds: 150_000_000)
        check(race.workdayDecision?.manual == true && race.workdayDecision?.isWorkday == true, "late response cannot overwrite manual decision")
        let bad = WorkdaySettings(enabled: true, source: .http, url: "file:///tmp/test")
        check(bad.validationError != nil, "invalid HTTP scheme rejected")
        let day = "2026-11-04", zone = "Asia/Tokyo"
        let payload = Data("{\"isWorkday\":true}".utf8)
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [FixtureHTTP.self]
        let session = URLSession(configuration: configuration); defer { session.invalidateAndCancel() }
        FixtureHTTP.handler = { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            guard query.first(where: { $0.name == "date" })?.value == day && query.first(where: { $0.name == "tz" })?.value == zone else { throw NSError(domain: "FixtureHTTP", code: 1) }
            return (200, payload)
        }
        check(try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session).isWorkday, "HTTP GET expands requested date and encoded timezone")
        var post = settings; post.method = "POST"; post.headers = "{\"X-Fixture-Date\":\"{date}\"}"; post.body = "{\"date\":\"{date}\",\"zone\":\"{timezone}\"}"
        FixtureHTTP.handler = { request in
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 1024)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; body.append(contentsOf: buffer.prefix(n)) }
            }
            let object = try JSONSerialization.jsonObject(with: body) as? [String: String]
            guard request.httpMethod == "POST", request.value(forHTTPHeaderField: "X-Fixture-Date") == day, object?["date"] == day, object?["zone"] == zone else { throw NSError(domain: "FixtureHTTP", code: 2) }
            return (200, payload)
        }
        check(try await WorkdayClient.http(post, date: day, timeZone: zone, session: session).isWorkday, "HTTP POST body and header placeholders reach URLSession")
        FixtureHTTP.handler = { _ in (200, Data("{\"isWorkday\":false}".utf8)) }
        check(try await !WorkdayClient.http(settings, date: day, timeZone: zone, session: session).isWorkday, "dateless false response marks rest day")
        FixtureHTTP.handler = { _ in (200, Data("{\"date\":\"2026-11-04\",\"isWorkday\":true}".utf8)) }
        check(try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session).isWorkday, "optional matching date accepted")
        FixtureHTTP.handler = { _ in (200, Data("{\"isWorkday\":true,\"override\":\"restday\"}".utf8)) }
        check(try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session).isWorkday, "obsolete override field has no effect")
        for response in ["{}", "{\"isWorkday\":1}", "{\"isWorkday\":\"false\"}", "{\"override\":\"workday\"}"] {
            let data = Data(response.utf8)
            FixtureHTTP.handler = { _ in (200, data) }
            do { _ = try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session); check(false, "missing boolean") } catch { check(true, "required boolean type enforced") }
        }
        let oldCache = Data("{\"date\":\"2026-11-04\",\"isWorkday\":false,\"override\":\"restday\",\"reason\":\"fixture\",\"manual\":true,\"fetchedAt\":0}".utf8)
        let migrated = try JSONDecoder().decode(WorkdayDecision.self, from: oldCache)
        check(!migrated.payload.isWorkday && migrated.payload.manuallyConfirmed, "legacy cache retains boolean and manual decision")
        FixtureHTTP.handler = { _ in (503, payload) }
        do { _ = try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session); check(false, "503 should fail") } catch { check(true, "non-success HTTP status rejected") }
        FixtureHTTP.handler = { _ in (200, Data("{\"date\":\"2026-11-03\",\"isWorkday\":true}".utf8)) }
        do { _ = try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session); check(false, "wrong date") } catch { check(true, "wrong-date HTTP response rejected") }
        FixtureHTTP.handler = { _ in (200, Data(repeating: 120, count: 65_537)) }
        do { _ = try await WorkdayClient.http(settings, date: day, timeZone: zone, session: session); check(false, "large response") } catch { check(true, "oversized HTTP response rejected") }
        let script = root.appendingPathComponent("work day ; literal.sh")
        try Data("[[ $# == 1 && \"$1\" == \"$IPLAN_DATE\" ]] || exit 9\nprintf '{\"isWorkday\":true}'\n".utf8).write(to: script)
        var shell = settings; shell.source = .shell; shell.scriptPath = script.path
        check(try await WorkdayClient.fetch(shell, date: day, timeZone: zone).isWorkday, "shell receives only the planning-date argument; script controls its own timezone")
        try Data("exit 7\n".utf8).write(to: script)
        do { _ = try await WorkdayClient.shell(shell, date: day); check(false, "nonzero shell") }
        catch DataIssue.shellExit(let code, let details) {
            check(code == 7 && details.isEmpty, "real exit code is preserved without inventing stderr")
        }
        let diagnostic = "error: unrecognized arguments: Asia/Shanghai"
        try Data("printf '\(diagnostic)\\n' >&2\nexit 2\n".utf8).write(to: script)
        do { _ = try await WorkdayClient.shell(shell, date: day); check(false, "stderr failure") }
        catch let issue as DataIssue {
            guard case .shellExit(let code, let details) = issue else { throw issue }
            check(code == 2 && details == diagnostic, "argument-parser diagnostic is returned with exit code")
            Localization.language = .en
            check(issue.errorDescription == L(.errorShellExitDetails, 2, diagnostic), "shell diagnostic has English application context")
            Localization.language = .zh
            check(issue.errorDescription == L(.errorShellExitDetails, 2, diagnostic), "shell diagnostic follows current language and preserves script stderr")
        }
        try Data("printf '{\"isWorkday\":true}'\nprintf 'warning' >&2\n".utf8).write(to: script)
        check(try await WorkdayClient.shell(shell, date: day).isWorkday, "stderr warnings do not fail a successful JSON result")
        try Data("printf '\(String(repeating: "x", count: 4200))' >&2\nexit 2\n".utf8).write(to: script)
        do { _ = try await WorkdayClient.shell(shell, date: day); check(false, "long diagnostic") }
        catch DataIssue.shellExit(_, let details) { check(details.count == 4097 && details.hasSuffix("…"), "displayed diagnostics are bounded") }
        try Data("/usr/bin/head -c 65537 /dev/zero >&2\nexit 2\n".utf8).write(to: script)
        do { _ = try await WorkdayClient.shell(shell, date: day); check(false, "oversized failing output") }
        catch DataIssue.invalid(let key) { check(key == .errorShellOutputSize, "output limit applies before decoding failed-process stderr") }
        try Data("kill -KILL $$\n".utf8).write(to: script)
        do { _ = try await WorkdayClient.shell(shell, date: day); check(false, "signalled shell") }
        catch DataIssue.shellSignal(let signal, _) { check(signal == 9, "signal termination is distinguished from a normal exit") }
        try Data("sleep 10\n".utf8).write(to: script)
        let started = ProcessInfo.processInfo.systemUptime
        do { _ = try await WorkdayClient.shell(shell, date: day, timeout: 0.15); check(false, "script timeout") } catch { check(ProcessInfo.processInfo.systemUptime - started < 2, "real shell timeout terminates process group promptly") }
        let activeShell = shell
        let running = Task { try await WorkdayClient.shell(activeShell, date: day) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let shutdownStart = ProcessInfo.processInfo.systemUptime
        WorkdayClient.cancelAllScripts()
        do { _ = try await running.value; check(false, "shutdown must stop shell") }
        catch { check(ProcessInfo.processInfo.systemUptime - shutdownStart < 1, "application shutdown synchronously kills running script groups") }
        store.stopWorkdaySync(); success.stopWorkdaySync(); race.stopWorkdaySync(); reloaded.stopWorkdaySync()
        print("PASS: \(checks) workday integration checks")
    }
}
