import Foundation

/// How Hostwatch gets into Full Disk Access. Since macOS 27.3 an app that was refused is no longer listed there, an app
/// can't be dragged in, and System Settings offers a few folders first: you add it with + and choose the whole disk.
/// There is no API for any of it, so the setup window says each step with the names of macOS's own buttons.
enum FullDiskAccessGuide {
    /// Apple's link since macOS 13 (ESClient.h). 27.3 dropped the older `com.apple.preference.security` one, and may
    /// stop at Privacy & Security with this one too: the first step says where to go on from there.
    static let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")!

    /// Whether macOS leaves adding the app to you.
    static func mustAdd(_ v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        (v.majorVersion, v.minorVersion) >= (27, 3)
    }

    /// What System Settings calls things, in the language it is shown in: Hostwatch is in English, the Mac may not be.
    struct Names: Equatable, Sendable {
        var page = "Full Disk Access"
        var folders = "Choose Folders"
        var bypass = "Bypass System Protections"
        var turnOn = "Turn On Full Disk Access"
        var quitLater = "Quit Later"

        init() {}

        /// `table`: System Settings' own words, by language, then by key. What isn't there stays English.
        init(table: [String: Any], languages: [String]) {
            guard let language = Bundle.preferredLocalizations(from: table.keys.sorted(), forPreferences: languages).first,
                  let words = table[language] as? [String: Any] else { return }
            func word(_ key: String, _ fallback: String) -> String {
                guard let w = words[key] as? String, (1...80).contains(w.count), !w.contains("%"), !w.contains("\n") else { return fallback }
                return w
            }
            page = word("ALL_FILES", page)
            folders = word("FDA_ASK_CHOOSE_FOLDERS", folders)
            bypass = word("FDA_ASK_BYPASS", bypass)
            turnOn = word("FDA_REVIEW_ALLOW", turnOn)
            quitLater = word("ALL_FILES_FDA_WARNING_QUIT_LATER", quitLater)
        }

        private static let file = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable"

        /// 3 MB of every language: read off the main thread, once per window.
        static func onThisMac(languages: [String] = Locale.preferredLanguages) -> Names {
            guard let data = FileManager.default.contents(atPath: file),
                  let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return Names() }
            return Names(table: table, languages: languages)
        }
    }

    /// One thing to press: what, where it is, and why.
    struct Step: Equatable, Sendable {
        /// How the control looks in System Settings, so it can be recognised.
        enum Control: Equatable, Sendable { case row(String), add, button(String), toggle(String) }
        var verb: String
        var control: Control
        var place: String
        var why: String

        /// "Click Bypass System Protections".
        var title: String {
            switch control {
            case .row(let name), .button(let name), .toggle(let name): "\(verb) \(name)"
            case .add: "\(verb) the plus button"
            }
        }
    }

    /// Every press in System Settings, in order. `folder`: where Hostwatch.app is, as Finder names it.
    static func steps(_ n: Names, mustAdd: Bool, folder: String = "Applications") -> [Step] {
        let open = Step(verb: "Open", control: .row(n.page), place: "In Privacy & Security, near the end of the list.",
                        why: "macOS shows launches and file opens only to apps allowed here.")
        guard mustAdd else {
            return [open, Step(verb: "Turn on", control: .toggle("Hostwatch"), place: "In the list of apps. Then enter your password.",
                               why: "Not listed? Click + under the list and choose Hostwatch in \(folder).")]
        }
        return [
            open,
            Step(verb: "Click", control: .add, place: "Under the list of apps. Then choose Hostwatch in \(folder).",
                 why: "macOS no longer lists apps by itself. Listed already? Turn on its switch."),
            Step(verb: "Click", control: .button(n.bypass), place: "In the window that opens. Not “\(n.folders)”.",
                 why: "With only some folders, macOS keeps launches and file opens hidden."),
            Step(verb: "Click", control: .button("OK"), place: "On every warning, one after another.",
                 why: "They list all this access allows. Hostwatch uses it to see which program opens what."),
            Step(verb: "Click", control: .button(n.turnOn), place: "Below the warnings. Then enter your password.",
                 why: "Only an administrator can allow this."),
        ]
    }

    /// The last thing macOS may ask. Quit Now would leave you to find Hostwatch again.
    static func ifAskedToQuit(_ n: Names, mustAdd: Bool) -> String {
        mustAdd ? "If macOS asks to quit Hostwatch, choose “\(n.quitLater)”, then click Quit & Reopen here."
            : "Turned it on and nothing happens? Click Quit & Reopen."
    }

    /// The folder to look in when macOS asks for the app. Opened straight from a download, macOS runs a hidden copy:
    /// its folder can't be named.
    static func folder(of bundlePath: String) -> String {
        guard !bundlePath.contains("/AppTranslocation/") else { return "the folder you keep it in" }
        return FileManager.default.displayName(atPath: (bundlePath as NSString).deletingLastPathComponent)
    }

    /// Where the guide stands: at the right edge, in the middle of its height, whole on the screen. System Settings
    /// opens in the middle, and the guide floats over it.
    static func frame(_ size: CGSize, on screen: CGRect, margin: CGFloat = 16) -> CGRect {
        let x = max(screen.minX, screen.maxX - size.width - margin)
        let y = min(max(screen.midY - size.height / 2, screen.minY), max(screen.minY, screen.maxY - size.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// Whether the first of these places that exists can be read. macOS's own privacy database comes first: folders you
    /// share one by one, Safari's or Mail's, open without the whole disk.
    static func canRead(_ probes: [String]) -> Bool {
        for path in probes where FileManager.default.fileExists(atPath: path) {
            let fd = open(path, O_RDONLY)
            if fd < 0 { if errno == EPERM || errno == EACCES { return false } else { continue } }
            close(fd)
            var folder: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue {
                return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
            }
            return true
        }
        return true
    }
}
