import AppKit
import Carbon.HIToolbox

struct HotKeyCombo: Codable, Equatable {
    var code: UInt32
    var mods: UInt32 // Carbon modifier mask
    var label: String

    static let `default` = HotKeyCombo(code: UInt32(kVK_ANSI_O), mods: UInt32(cmdKey | optionKey), label: "⌥⌘O")
    static let snip = HotKeyCombo(code: UInt32(kVK_ANSI_4), mods: UInt32(cmdKey | optionKey | shiftKey), label: "⌥⇧⌘4") // macOS's ⇧⌘4, plus ⌥
}

/// User settings, persisted in UserDefaults. The static accessors are safe to read from any thread.
final class Settings: ObservableObject {
    static let shared = Settings()
    private static let d = UserDefaults.standard

    @Published var author: String { didSet { Self.d.set(author, forKey: "author") } }
    @Published var onboarded: Bool { didSet { Self.d.set(onboarded, forKey: "onboarded") } }
    @Published var hotKey: HotKeyCombo {
        didSet { Self.d.set(try? JSONEncoder().encode(hotKey), forKey: "hotKey") }
    }
    /// Screenshot to the clipboard (see `SnipCapture`).
    @Published var snipHotKey: HotKeyCombo {
        didSet { Self.d.set(try? JSONEncoder().encode(snipHotKey), forKey: "snipHotKey") }
    }
    @Published var doubleTapOption: Bool { didSet { Self.d.set(doubleTapOption, forKey: "doubleTapOption") } }
    /// The project new comments go to where nothing else decides, as a `ProjectRef` (on any connected server, or a local
    /// one); nil keeps them on this Mac. The servers are `Rome.servers`, their tokens in the Keychain.
    @Published var ticketsProject: String? {
        didSet {
            Self.d.set(ticketsProject, forKey: "ticketsProject")
            // A local project is temporary: when it's deleted, the default from before it is back.
            if ProjectRef.localID(ticketsProject) != nil, ProjectRef.localID(oldValue) == nil { Self.d.set(oldValue, forKey: "defaultBeforeLocal") }
        }
    }

    /// How to start comment mode, for hints.
    var triggerLabel: String { doubleTapOption ? "⌥⌥ (double-tap Option)" : hotKey.label }

    private init() {
        Rome.migrate() // before reading the default project
        Self.d.register(defaults: ["author": NSUserName(), "doubleTapOption": true])
        author = Self.d.string(forKey: "author") ?? NSUserName()
        onboarded = Self.d.bool(forKey: "onboarded")
        doubleTapOption = Self.d.bool(forKey: "doubleTapOption")
        ticketsProject = Self.d.string(forKey: "ticketsProject")
        hotKey = Self.d.data(forKey: "hotKey").flatMap { try? JSONDecoder().decode(HotKeyCombo.self, from: $0) } ?? .default
        snipHotKey = Self.d.data(forKey: "snipHotKey").flatMap { try? JSONDecoder().decode(HotKeyCombo.self, from: $0) } ?? .snip
    }

    /// The default project (a `ProjectRef`), from any thread.
    static var ticketsProjectRef: String? { d.string(forKey: "ticketsProject") }

    /// The project (a `ProjectRef`) last picked at a site or app (see `ProjectChoices.place`); "" kept it on this Mac.
    /// From any thread.
    static func lastPick(at place: String) -> String? { (d.dictionary(forKey: "projectPicks") as? [String: String])?[place] }

    /// A pick in a comment box: remembered for its site or app, and the default for places without one yet.
    /// Not where a project's domains decide: a different pick there is a one-off. From any thread.
    static func chooseProject(_ project: String?, at place: String?) {
        if let place, Tickets.choices.match(place) != nil { return }
        DispatchQueue.main.async {
            if let place {
                var picks = d.dictionary(forKey: "projectPicks") as? [String: String] ?? [:]
                picks[place] = project ?? ""
                d.set(picks, forKey: "projectPicks")
            }
            if shared.ticketsProject != project { shared.ticketsProject = project }
        }
    }

    /// A local project was deleted. Picks per site that name it just stop counting (see `ProjectChoices.pick`).
    static func projectGone(_ ref: String) {
        DispatchQueue.main.async {
            if shared.ticketsProject == ref { shared.ticketsProject = d.string(forKey: "defaultBeforeLocal") }
        }
    }

    static var authorName: String {
        let a = (d.string(forKey: "author") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return a.isEmpty ? NSUserName() : a
    }
}
