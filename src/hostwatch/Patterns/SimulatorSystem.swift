import Foundation

/// The iOS Simulator's own system: a read-only runtime that cryptexd mounts under a random name, whose launch services
/// start its daemons all day. Apple-signed ones are one pattern, like macOS's own (`macOS system service`).
/// source: docs/adr/0030-apple-code-and-generated-folders.md
enum SimulatorSystem {
    static let servicePattern = "iOS Simulator system service"

    /// The programs that start the Simulator's services, as launchd and xpcproxy do macOS's.
    static let launchers: Set<String> = ["launchd_sim", "xpcproxy_sim"]

    /// "…/SimulatorRuntime-v24.2.8117.0.My8ksa/…/iOS 27.2.simruntime/Contents/Resources/RuntimeRoot" for a path inside
    /// a runtime (mounted by cryptexd, or an older one under CoreSimulator/Volumes), or nil.
    static func runtimeRoot(_ path: String) -> String? {
        guard path.hasPrefix("/private/var/run/com.apple.security.cryptexd/mnt/") || path.hasPrefix("/var/run/com.apple.security.cryptexd/mnt/")
                || path.hasPrefix("/Library/Developer/CoreSimulator/Volumes/"),
              let r = path.range(of: ".simruntime/Contents/Resources/RuntimeRoot/") else { return nil }
        return String(path[..<r.upperBound].dropLast())
    }

    /// A Simulator launcher starting a program of the same runtime that Apple signed, and that is no shell or tool.
    static func isService(parent: String, target: String, apple: (String) -> Bool) -> Bool {
        guard launchers.contains((parent as NSString).lastPathComponent), let root = runtimeRoot(parent),
              runtimeRoot(target) == root, !SignatureBuilder.isLolbin(target) else { return false }
        return apple(parent) && apple(target)
    }

    /// The runtime's mount name changes with each mount ("SimulatorRuntime-v24.2.8117.0.My8ksa"): one name in patterns.
    static let mountRewrite = (#"(SimulatorRuntime)-v[^/]+"#, "$1-<mount>")
}
