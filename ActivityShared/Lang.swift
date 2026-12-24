import Foundation

/// The words of the app: one file per language in Shared/lang, the same for lang.ts and Lang.kt (docs/languages.md).
/// `tr` takes the path of a text ("tips.fines.title") or, for the "app" section, the English text itself.
enum Lang {
    static let supported = ["en", "de"]

    /// The name of each language in itself, for the picker in Settings.
    static func name(_ language: String) -> String { language == "de" ? "Deutsch" : "English" }

    /// English until another language is picked in Settings. In the App Group, so the widgets see it.
    static var current = stored

    /// For dates and the voice: the language of the app, the region of the device.
    static var locale: Locale {
        var parts = Locale.Components(locale: .current)
        parts.languageComponents.languageCode = Locale.LanguageCode(current)
        return Locale(components: parts)
    }

    private static let key = "language"
    private static var stored: String {
        let language = SharedStore.defaults?.string(forKey: key) ?? UserDefaults.standard.string(forKey: key) ?? "en"
        return supported.contains(language) ? language : "en"
    }

    static func pick(_ language: String) {
        SharedStore.defaults?.set(language, forKey: key)
        UserDefaults.standard.set(language, forKey: key)
        current = stored
    }

    /// The widgets run in a process of their own: they read the language again before they draw.
    static func refresh() { current = stored }

    /// Whether there is such a text (in English, so in every language).
    static func has(_ key: String) -> Bool { texts["en"]?[key] != nil }

    /// The text in the current language, else in English, else the key itself (up to a `|`).
    fileprivate static func text(_ key: String) -> String {
        texts[current]?[key] ?? texts["en"]?[key] ?? String(key.prefix { $0 != "|" })
    }

    private static let texts = Dictionary(uniqueKeysWithValues: supported.map { ($0, load($0)) })

    private static func load(_ language: String) -> [String: String] {
        guard let url = Bundle.main.url(forResource: language, withExtension: "json")
                ?? Bundle.main.url(forResource: language, withExtension: "json", subdirectory: "lang"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            assertionFailure("\(language).json missing or broken")
            return [:]
        }
        var texts: [String: String] = [:]
        func add(_ section: [String: Any], path: String) {
            for (key, value) in section {
                if let text = value as? String {
                    texts[path + key] = text
                } else if let section = value as? [String: Any] {
                    add(section, path: path.isEmpty && key == "app" ? "" : "\(path)\(key).")
                }
            }
        }
        add(file, path: "")
        return texts
    }
}

/// The text in the current language. `{name}` is replaced by `args["name"]`.
func tr(_ key: String, _ args: [String: CustomStringConvertible] = [:]) -> String {
    let text = Lang.text(key)
    if args.isEmpty { return text }
    return text.replacing(#/\{(\w+)\}/#) { match in args[String(match.1)]?.description ?? String(match.0) }
}

/// A formatted number the way the language writes it: "15.7" → "15,7".
func num(_ text: String) -> String { text.replacingOccurrences(of: ".", with: tr("format.decimal")) }
func num1(_ value: Double) -> String { num(String(format: "%.1f", value)) }
