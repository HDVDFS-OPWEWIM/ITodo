import Foundation
import Darwin

typealias WorkdayFetcher = @Sendable (WorkdaySettings, String, String) async throws -> WorkdayPayload

enum WorkdayClient {
    private static let shellLock = NSLock()
    private static var shellGroups = Set<pid_t>()
    private static var shuttingDown = false
    private static func launchShell(_ spawn: (inout pid_t) -> Int32) throws -> pid_t {
        shellLock.lock(); defer { shellLock.unlock() }
        guard !shuttingDown else { throw CancellationError() }
        var pid: pid_t = 0
        guard spawn(&pid) == 0 else { throw DataIssue.invalid(.errorShellLaunch) }
        shellGroups.insert(pid)
        return pid
    }
    private static func stopShell(_ pid: pid_t) {
        shellLock.lock(); defer { shellLock.unlock() }
        if shellGroups.remove(pid) != nil { kill(-pid, SIGKILL) }
    }
    static func cancelAllScripts() {
        shellLock.lock(); defer { shellLock.unlock() }
        shuttingDown = true
        for pid in shellGroups { kill(-pid, SIGKILL) }
        shellGroups.removeAll()
    }
    static func fetch(_ settings: WorkdaySettings, date: String, timeZone: String) async throws -> WorkdayPayload {
        if settings.source == .http { return try await http(settings, date: date, timeZone: timeZone) }
        return try await shell(settings, date: date)
    }
    static func http(_ settings: WorkdaySettings, date: String, timeZone: String, session suppliedSession: URLSession? = nil) async throws -> WorkdayPayload {
        func expand(_ value: String) -> String { value.replacingOccurrences(of: "{date}", with: date).replacingOccurrences(of: "{timezone}", with: timeZone) }
        // Encode variable values without allowing them to introduce query separators.
        let escapedZone = timeZone.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? timeZone
        let address = settings.url.replacingOccurrences(of: "{date}", with: date).replacingOccurrences(of: "{timezone}", with: escapedZone)
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { throw DataIssue.invalid(.errorHttpUrl) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = settings.method
        let headers = try JSONDecoder().decode([String: String].self, from: Data(settings.headers.utf8))
        for (key, value) in headers { request.setValue(expand(value), forHTTPHeaderField: key) }
        if settings.method == "POST" {
            request.httpBody = Data(expand(settings.body).utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 8
        let session = suppliedSession ?? URLSession(configuration: configuration)
        defer { if suppliedSession == nil { session.invalidateAndCancel() } }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode) else { throw DataIssue.invalid(.errorHttpStatus) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 65_536 else { throw DataIssue.invalid(.errorHttpResponseSize) }
                data.append(byte)
            }
            return try WorkdayPayload.decode(data, date: date)
        } catch is CancellationError { throw CancellationError() }
        catch let error as DataIssue { throw error }
        catch { throw DataIssue.invalid(.errorHttpRequest) }
    }
    static func shell(_ settings: WorkdaySettings, date: String, timeout: TimeInterval = 8) async throws -> WorkdayPayload {
        try Task.checkCancellation()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IPlan-workday-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let out = folder.appendingPathComponent("stdout"), err = folder.appendingPathComponent("stderr")
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, out.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, err.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP)); posix_spawnattr_setpgroup(&attributes, 0)
        var environment = ProcessInfo.processInfo.environment
        environment["IPLAN_DATE"] = date
        let strings: [String] = ["/bin/zsh", settings.scriptPath, date]
        let arguments: [UnsafeMutablePointer<CChar>?] = strings.map { text in text.withCString { strdup($0) } } + [nil]
        let variables: [UnsafeMutablePointer<CChar>?] = environment.map { pair in (pair.key + "=" + pair.value).withCString { strdup($0) } } + [nil]
        defer { for value in arguments + variables { free(value) } }
        let pid = try launchShell { pid in
            arguments.withUnsafeBufferPointer { argv in variables.withUnsafeBufferPointer { env in
                posix_spawn(&pid, "/bin/zsh", &actions, &attributes, UnsafeMutablePointer(mutating: argv.baseAddress!), UnsafeMutablePointer(mutating: env.baseAddress!))
            } }
        }
        var reaped = false
        defer {
            // A dedicated process group also stops children left behind by a script.
            stopShell(pid)
            if !reaped { var status: Int32 = 0; _ = waitpid(pid, &status, 0) }
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var terminationStatus: Int32 = 0
        while true {
            try Task.checkCancellation()
            var status: Int32 = 0
            let ended = waitpid(pid, &status, WNOHANG)
            if ended == pid {
                reaped = true
                terminationStatus = status
                stopShell(pid)
                break
            }
            guard ended >= 0 else { throw DataIssue.invalid(.errorShellStatus) }
            for file in [out, err] {
                let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
                guard size <= 65_536 else { throw DataIssue.invalid(.errorShellOutputSize) }
            }
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw DataIssue.invalid(.errorShellTimeout) }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        for file in [out, err] {
            let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
            guard size <= 65_536 else { throw DataIssue.invalid(.errorShellOutputSize) }
        }
        if terminationStatus != 0 {
            let data = try Data(contentsOf: err)
            let stderr = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let details = String(stderr.prefix(4096)) + (stderr.count > 4096 ? "…" : "")
            // Darwin waitpid packs the exit code in bits 8–15 and signal in bits 0–6.
            let signal = terminationStatus & 0x7f
            if signal != 0 { throw DataIssue.shellSignal(signal, details) }
            throw DataIssue.shellExit((terminationStatus >> 8) & 0xff, details)
        }
        return try WorkdayPayload.decode(Data(contentsOf: out), date: date)
    }
}
