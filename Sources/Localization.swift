import Foundation

// Stored identifiers stay stable across languages; only presentation strings change.
enum AppLanguage: String, Codable, CaseIterable {
    case system, zh, en
    var title: String { switch self { case .system: return L(.appearanceSystem); case .zh: return L(.languageChinese); case .en: return L(.languageEnglish) } }
}
enum Localization {
    static var language: AppLanguage = .system
    static var isEnglish: Bool {
        switch language {
        case .en: return true
        case .zh: return false
        case .system: return !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }
    static var locale: Locale { Locale(identifier: isEnglish ? "en_US" : "zh_CN") }
    static func unitTitle(_ unit: String) -> String {
        // Legacy database aliases for built-in units, never translation keys.
        switch unit {
        case "次", "times": return L(.unitTimes)
        case "杯", "cups": return L(.unitCups)
        default: return unit // Custom units are user content.
        }
    }
    // Foundation descriptions follow the OS language, which can differ from the app.
    // Keep the original error until presentation, then translate its category here.
    static func errorDescription(_ error: Error) -> String {
        if let issue = error as? DataIssue { return issue.errorDescription ?? "" }
        if error is DecodingError { return L(.errorJsonDecode) }
        if error is EncodingError { return L(.errorJsonEncode) }
        if error is CancellationError { return L(.errorCancelled) }
        let failure = error as NSError
        if failure.domain == NSCocoaErrorDomain {
            switch failure.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return L(.errorFileMissing)
            case NSFileReadNoPermissionError: return L(.errorFileReadPermission)
            case NSFileWriteNoPermissionError: return L(.errorFileWritePermission)
            case NSFileWriteOutOfSpaceError: return L(.errorDiskFull)
            case NSFileWriteVolumeReadOnlyError: return L(.errorReadOnlyDestination)
            case NSPropertyListReadCorruptError, NSFileReadCorruptFileError: return L(.errorJsonDecode)
            default: return L(.errorFileAccess)
            }
        }
        if failure.domain == NSURLErrorDomain { return L(.errorHttpRequest) }
        if failure.domain == NSPOSIXErrorDomain {
            switch failure.code {
            case Int(EPERM), Int(EACCES): return L(.errorFilePermission)
            case Int(ENOENT): return L(.errorFileMissing)
            case Int(ENOSPC): return L(.errorDiskFull)
            case Int(EROFS): return L(.errorReadOnlyDestination)
            default: break
            }
        }
        return L(.errorUnknown, failure.domain, failure.code)
    }
}

private let localizedArguments = try! NSRegularExpression(pattern: #"\{([0-9]+)\}"#)

func L(_ key: L10nKey, _ arguments: Any...) -> String {
    let table = Localization.isEnglish ? GeneratedLocalization.en : GeneratedLocalization.zh
    var text = table[key] ?? GeneratedLocalization.en[key] ?? key.rawValue
    assert(arguments.count == key.argumentCount, "Wrong argument count for \(key.rawValue)")
    // Replace from the end so argument contents cannot be interpreted as templates.
    for match in localizedArguments.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
        guard let index = Int((text as NSString).substring(with: match.range(at: 1))), arguments.indices.contains(index), let range = Range(match.range, in: text) else { continue }
        text.replaceSubrange(range, with: String(describing: arguments[index]))
    }
    return text
}
func displayDate(_ date: Date, time: Bool = false) -> String {
    date.formatted(Date.FormatStyle(date: .abbreviated, time: time ? .shortened : .omitted).locale(Localization.locale))
}
