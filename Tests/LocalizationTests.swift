import Foundation

@main struct LocalizationTests {
    static func main() throws {
        var count = 0
        func check(_ condition: Bool, _ message: String) throws {
            count += 1
            guard condition else { throw LocalizationCatalog.Invalid(message: "FAIL: " + message) }
        }
        func data(_ rows: [[String: Any]]) throws -> Data { try JSONSerialization.data(withJSONObject: rows) }
        func rejects(_ rows: [[String: Any]], _ message: String) throws {
            do {
                _ = try LocalizationCatalog(data: data(rows))
            } catch is LocalizationCatalog.Invalid { count += 1; return }
            throw LocalizationCatalog.Invalid(message: "FAIL: accepted " + message)
        }
        let today: [String: Any] = ["key": "tabs.today", "en": "Today", "zh": "今日计划"]
        let error: [String: Any] = ["key": "error.save", "en": "Save failed: {0}", "zh": "保存失败：{0}"]
        let catalog = try LocalizationCatalog(data: data([today, error]))
        try check(catalog.rows.map(\.key) == ["error.save", "tabs.today"], "stable key order")
        try check(catalog.rows.map(\.swiftName) == ["errorSave", "tabsToday"], "semantic keys generate Swift identifiers")
        try check(catalog.argumentCount(catalog.rows[0]) == 1 && catalog.argumentCount(catalog.rows[1]) == 0, "format argument count")
        let output = try catalog.outputs()
        try check(Set(output.keys) == Set(["Localization/Generated/en.json", "Localization/Generated/zh.json", "Sources/Generated/Localization.generated.swift"]), "portable language packs and Swift output")
        try check(output == catalog.outputs(), "deterministic generation")
        for language in ["en", "zh"] {
            let values = try JSONDecoder().decode([String: String].self, from: output["Localization/Generated/\(language).json"]!)
            try check(Set(values.keys) == Set(["tabs.today", "error.save"]), "same keys in " + language)
            try check(values["tabs.today"] == (language == "en" ? "Today" : "今日计划"), "correct value in " + language)
        }
        try check(catalog.swiftSource().contains("case tabsToday = \"tabs.today\""), "Swift references semantic keys")
        try rejects([], "empty table")
        try rejects([today, today], "duplicate keys")
        for key in ["今日计划", "today", "tabs.today ", "tabs..today", "Tabs.today", "tabs.today!", "tabs.today\n"] {
            var row = today; row["key"] = key
            try rejects([row], "invalid key: " + key)
        }
        try rejects([["key": "tabs.fooBar", "en": "a", "zh": "甲"], ["key": "tabs.foo.bar", "en": "b", "zh": "乙"]], "Swift case collision")
        for key in ["all.cases", "raw.value", "argument.count"] {
            try rejects([["key": key, "en": "value", "zh": "值"]], "reserved generated identifier")
        }
        for language in ["en", "zh"] {
            var row = today; row.removeValue(forKey: language)
            try rejects([row], "missing " + language)
            row = today; row[language] = " \n "
            try rejects([row], "blank " + language)
            row = today; row[language] = 12
            try rejects([row], "non-string " + language)
        }
        var extra = today; extra["note"] = "unexpected column"
        try rejects([extra], "unknown column")
        for (en, zh) in [("{0}", "无参数"), ("{0}", "{1}"), ("{1}", "{1}"), ("{0} {0}", "{0}"), ("{date}", "{timezone}"), ("{32}", "{32}"), ("{999999999999999999999}", "{999999999999999999999}")] {
            try rejects([["key": "format.value", "en": en, "zh": zh]], "placeholder mismatch or invalid index")
        }
        let escaped = "Quotes \" \\ slash / emoji 🗓\nNext line {0}"
        let escapedCatalog = try LocalizationCatalog(data: data([["key": "format.escaped", "en": escaped, "zh": escaped]]))
        let escapedValues = try JSONDecoder().decode([String: String].self, from: escapedCatalog.languageData("en"))
        try check(escapedValues["format.escaped"] == escaped, "JSON preserves quotes, slashes, Unicode, and newlines")
        let changed = try LocalizationCatalog(data: data([["key": "tabs.today", "en": "Today", "zh": "今天"]]))
        try check(changed.rows[0].swiftName == "tabsToday", "copy edits do not change key identity")
        print("PASS: \(count) localization catalog and generator checks")
    }
}
