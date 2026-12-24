import Foundation

/// What the binary says to `--help`, and to a flag it doesn't know or that misses its value.
enum CommandLineHelp {
    static let usage = """
        usage: Hostwatch [flag]

        Without a flag, the app opens.
          --export-history [file or folder]   print the recorded events as JSON lines
          --metrics-probe                     three readings of CPU, memory, network and disk
          --mcp                               the read-only MCP server (Settings > Coding Agents registers it)
          --claude-hook                       Claude Code's check before each command (Hostwatch installs it)
          --help                              this text

        More: Help > Hostwatch Help, under Advanced and command line.
        """

    /// Nil opens the app. macOS's own arguments start with one dash (`-psn_0_1`, `-AppleLanguages`) and pass.
    static func answer(_ args: [String]) -> (text: String, code: Int32)? {
        guard let flag = args.dropFirst().first(where: { $0.hasPrefix("--") || $0 == "-h" }) else { return nil }
        if flag == "--help" || flag == "-h" { return (usage, 0) }
        #if DEMO
        if flag == Demo.flag { return nil }
        #endif
        return ("Hostwatch: \(flag) is unknown, or misses its value.\n\n" + usage, 64)
    }
}
