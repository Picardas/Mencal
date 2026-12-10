import Foundation
import Testing
@testable import Mencal

/// The string catalog, read from the source tree: Xcode only reports a missing or stale string
/// when someone opens the catalog. Skipped where the source tree can't be read; a file that's there
/// but doesn't decode fails. Not `notInSandbox`: Xcode's sandboxed test host can read the source tree,
/// so these run in both tiers.
@Suite(.enabled(if: StringCatalog.isReadable, "the source tree's Localizable.xcstrings isn't readable here"))
struct StringCatalogTests {
    private let catalog: StringCatalog.Catalog?

    init() throws {
        catalog = try StringCatalog.load()
    }

    /// Counts in English sentences, which need "1 earlier event" rather than "1 earlier events".
    nonisolated private static let plurals = ["%lld earlier events", "%lld events", "%lld more earlier events", "%lld more events", "%lld more events in %@", "%lld more events in Calendar"]

    /// US spellings and the en-GB spellings that replace them (development-language text is US
    /// English; System Settings uses the British forms when English (UK) is the language).
    nonisolated private static let britishSpellings = [
        "color": "colour", "center": "centre", "gray": "grey", "canceled": "cancelled", "labeled": "labelled",
        "behavior": "behaviour", "neighbor": "neighbour", "favorite": "favourite",
        "minimiz": "minimis", "customiz": "customis", "organiz": "organis", "recogniz": "recognis",
    ]

    @Test func decodesWithEnglishAsTheSource() throws {
        let catalog = try #require(catalog)
        #expect(catalog.sourceLanguage == "en")
        #expect(!catalog.strings.isEmpty)
    }

    @Test(arguments: plurals)
    func countsHaveOneAndOtherPlurals(key: String) throws {
        let catalog = try #require(catalog)
        let plural = try #require(catalog.strings[key]?.localizations?["en"]?.variations?.plural, "no plural for \(key)")
        #expect(plural["one"]?.stringUnit != nil)
        #expect(plural["other"]?.stringUnit != nil)
    }

    @Test func everyUSSpellingHasABritishVariant() throws {
        let catalog = try #require(catalog)
        for (key, entry) in catalog.strings {
            let lowered = key.lowercased()
            for (us, british) in Self.britishSpellings where lowered.contains(us) {
                let value = entry.localizations?["en-GB"]?.stringUnit?.value.lowercased()
                #expect(value?.contains(british) == true, "no en-GB for \(key)")
                #expect(value?.contains(us) == false, "en-GB for \(key) still says \(us)")
            }
        }
    }

    @Test func theDevelopmentLanguageIsUSEnglish() throws {
        let catalog = try #require(catalog)
        for key in catalog.strings.keys {
            let lowered = key.lowercased()
            for british in Self.britishSpellings.values {
                #expect(!lowered.contains(british), "British spelling in \(key)")
            }
        }
    }

    /// A key no longer in the code: Xcode would mark it stale. Keys with format specifiers are
    /// checked by `everyParameterizedKeyIsStillInTheCode`.
    @Test func everyPlainKeyIsStillInTheCode() throws {
        let catalog = try #require(catalog)
        let source = try StringCatalog.swiftSource()
        #expect(!source.isEmpty)
        for key in catalog.strings.keys where !key.contains("%") {
            #expect(source.contains("\"\(key)\""), "stale: \(key)")
        }
    }

    /// A parameterized key (`%@`, `%lld`) no longer in the code: matches Swift string
    /// interpolations (`\(...)`) in place of format specifiers.
    @Test func everyParameterizedKeyIsStillInTheCode() throws {
        let catalog = try #require(catalog)
        let source = try StringCatalog.swiftSource()
        #expect(!source.isEmpty)
        let interpolation = #"\\\((?:[^()"\n]|\((?:[^()"\n]|\([^()"\n]*\))*\))+\)"#
        let specifierRegex = try NSRegularExpression(pattern: #"%@|%lld"#)
        for key in catalog.strings.keys where key.contains("%") {
            let nsKey = key as NSString
            let matches = specifierRegex.matches(in: key, range: NSRange(location: 0, length: nsKey.length))
            #expect(!matches.isEmpty, "unexpected format specifier in \(key)")
            var pattern = "\""
            var cursor = 0
            for match in matches {
                let literal = nsKey.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                pattern += NSRegularExpression.escapedPattern(for: literal)
                pattern += interpolation
                cursor = match.range.location + match.range.length
            }
            let tail = nsKey.substring(from: cursor)
            pattern += NSRegularExpression.escapedPattern(for: tail)
            pattern += "\""
            let regex = try NSRegularExpression(pattern: pattern)
            let range = NSRange(location: 0, length: (source as NSString).length)
            #expect(regex.firstMatch(in: source, range: range) != nil, "stale parameterized key: \(key)")
        }
    }

    @Test func generalSettingsShortcutStringsAreCataloged() throws {
        let catalog = try #require(catalog)
        for key in [
            "Keyboard", "Keyboard shortcut", "Open Mencal", "Press shortcut…", "Reset",
            "Navigate calendar with keyboard",
            "Use arrow keys to move between days, [ and ] for months, T for today, and Return to open.",
            "This shortcut couldn't be registered. It may already be in use.",
        ] {
            #expect(catalog.strings[key] != nil, "missing catalog entry: \(key)")
        }
    }

    @Test func phaseFourStringsAreCataloged() throws {
        let catalog = try #require(catalog)
        let plainKeys = [
            "Date", "Icon only", "Next event",
            "Shows a calendar icon with today's day number.",
            "Shows your next timed event today with a countdown, or the date when none remain.",
            "In progress", "Join", "Join meeting", "Now", "Pending", "Tentative",
            "Agenda", "Selected day", "Upcoming week (automatic)",
        ]
        for key in plainKeys {
            #expect(catalog.strings[key] != nil, "missing catalog entry: \(key)")
        }
        let localizedKeys = [
            "menubar.nextEvent.now": "%@ · Now",
            "menubar.nextEvent.inMinutes": "%1$@ · in %2$lldm",
            "menubar.nextEvent.inHours": "%1$@ · in %2$lldh",
            "menubar.nextEvent.inHoursMinutes": "%1$@ · in %2$lldh %3$lldm",
            "Mencal, %@, %@": "Mencal, %1$@, %2$@",
        ]
        for (key, expected) in localizedKeys {
            #expect(catalog.strings[key]?.localizations?["en"]?.stringUnit?.value == expected, "bad value for: \(key)")
        }
    }

    @Test func upcomingCompactStringsAreCataloged() throws {
        let catalog = try #require(catalog)
        for key in [
            "Upcoming",
            " · %lld this week",
            "menu.header.relativeDate",
            "All-day",
            "Until %@",
            "Tentative",
            "Pending",
            "Video call",
        ] {
            #expect(catalog.strings[key] != nil, "missing catalog entry: \(key)")
        }
    }

    @Test func everyLocalizedLiteralInSettingsAndMenuViewsExistsInCatalog() throws {
        let catalog = try #require(catalog)
        let settingsFiles = try StringCatalog.swiftFiles(inSubdirectory: "Settings")
        let menuFiles = try StringCatalog.swiftFiles(inSubdirectory: "Menu")
        let files = settingsFiles + menuFiles
        #expect(!files.isEmpty)

        let literalCallRegexes = try [
            NSRegularExpression(pattern: #"String\(\s*localized:\s*"((?:\\.|[^"\\])*)""#),
            NSRegularExpression(pattern: #"\b(?:Text|Toggle|Picker|Button|Section|LabeledContent|TextField|\.accessibilityLabel)\(\s*"((?:\\.|[^"\\])*)""#),
            NSRegularExpression(pattern: #"case\s+\.(?:iconOnly|nextEvent):\s*"((?:\\.|[^"\\])*)""#),
        ]

        let interpolationRegex = try NSRegularExpression(pattern: #"\\\((?:[^()"\n]|\((?:[^()"\n]|\([^()"\n]*\))*\))+\)"#)
        var checkedCount = 0

        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let nsSource = source as NSString
            let fullRange = NSRange(location: 0, length: nsSource.length)

            for regex in literalCallRegexes {
                for match in regex.matches(in: source, range: fullRange) {
                    let rawLiteral = nsSource.substring(with: match.range(at: 1))
                    guard !rawLiteral.isEmpty else { continue }
                    checkedCount += 1

                    let interpMatches = interpolationRegex.matches(
                        in: rawLiteral,
                        range: NSRange(location: 0, length: (rawLiteral as NSString).length)
                    )
                    if interpMatches.isEmpty {
                        #expect(
                            catalog.strings[rawLiteral] != nil,
                            "missing catalog key '\(rawLiteral)' from \(file.lastPathComponent)"
                        )
                    } else {
                        // Match catalog keys using positional or non-positional %@ / %lld specifiers.
                        let nsLiteral = rawLiteral as NSString
                        var pattern = "^"
                        var cursor = 0
                        for interp in interpMatches {
                            let piece = nsLiteral.substring(
                                with: NSRange(location: cursor, length: interp.range.location - cursor)
                            )
                            pattern += NSRegularExpression.escapedPattern(for: piece)
                            pattern += #"(?:%@|%lld)"#
                            cursor = interp.range.location + interp.range.length
                        }
                        pattern += NSRegularExpression.escapedPattern(for: nsLiteral.substring(from: cursor))
                        pattern += "$"
                        let keyRegex = try NSRegularExpression(pattern: pattern)
                        let found = catalog.strings.keys.contains { key in
                            keyRegex.firstMatch(
                                in: key,
                                range: NSRange(location: 0, length: (key as NSString).length)
                            ) != nil
                        }
                        #expect(
                            found,
                            "missing parameterized catalog key for '\(rawLiteral)' from \(file.lastPathComponent)"
                        )
                    }
                }
            }
        }
        #expect(checkedCount > 30)
    }
}

/// Localizable.xcstrings in the source tree, found from this file's own path.
nonisolated enum StringCatalog {
    struct Catalog: Decodable {
        var sourceLanguage: String
        var strings: [String: Entry]
    }

    struct Entry: Decodable {
        var localizations: [String: Localization]?
    }

    struct Localization: Decodable {
        var stringUnit: StringUnit?
        var variations: Variations?
    }

    struct Variations: Decodable {
        var plural: [String: Localization]?
    }

    struct StringUnit: Decodable {
        var state: String
        var value: String
    }

    /// The app's source folder, `Mencal`, beside `MencalTests`.
    static let appSources = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Mencal", isDirectory: true)

    static var file: URL { appSources.appendingPathComponent("Localizable.xcstrings") }

    static var isReadable: Bool { FileManager.default.isReadableFile(atPath: file.path) }

    static func load() throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
    }

    /// Every Swift file of the app, joined. A file that can't be read fails the test, rather than
    /// quietly leaving keys unfound.
    static func swiftSource() throws -> String {
        let files = FileManager.default.enumerator(at: appSources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    static func swiftFiles(inSubdirectory subdirectory: String) throws -> [URL] {
        let dir = appSources.appendingPathComponent(subdirectory, isDirectory: true)
        return (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? [])
            .sorted { $0.path < $1.path }
    }
}
