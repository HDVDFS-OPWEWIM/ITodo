import Foundation

@main struct GenerateLocalization {
    static func main() {
        do { try run() }
        catch { fputs("Localization generation failed: \(error.localizedDescription)\n", stderr); exit(1) }
    }

    static func run() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let rootPath = arguments.first else { throw LocalizationCatalog.Invalid(message: "Missing project directory.") }
        let root = URL(fileURLWithPath: rootPath, isDirectory: true)
        let options = Array(arguments.dropFirst())
        if options == ["--help"] {
            print("Usage: /bin/zsh ./Scripts/generate-localizations.command [--check | --import table.json]")
            return
        }
        let check = options == ["--check"]
        let importing = options.count == 2 && options[0] == "--import"
        guard options.isEmpty || check || importing else { throw LocalizationCatalog.Invalid(message: "Use --check, --import table.json, or no options.") }
        let canonical = root.appendingPathComponent("Localization/translations.json")
        let source = importing ? URL(fileURLWithPath: options[1]) : canonical
        let data = try Data(contentsOf: source)
        let catalog = try LocalizationCatalog(data: data)
        let outputs = try catalog.outputs()
        if check {
            let stale = outputs.keys.sorted().filter { (try? Data(contentsOf: root.appendingPathComponent($0))) != outputs[$0] }
            guard stale.isEmpty else {
                throw LocalizationCatalog.Invalid(message: "Generated files are stale: \(stale.joined(separator: ", ")). Run /bin/zsh ./Scripts/generate-localizations.command.")
            }
            print("PASS: \(catalog.rows.count) translation keys; generated language packs and Swift keys are current.")
            return
        }
        // Validate the complete table and render every output before changing files.
        if importing && (try? Data(contentsOf: canonical)) != data { try data.write(to: canonical, options: .atomic) }
        for relative in outputs.keys.sorted() {
            let destination = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? Data(contentsOf: destination)) != outputs[relative] { try outputs[relative]!.write(to: destination, options: .atomic) }
        }
        print("Generated en.json, zh.json, and Swift resources from \(catalog.rows.count) translation keys.")
    }
}
