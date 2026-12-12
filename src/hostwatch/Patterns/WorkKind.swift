import Foundation

/// Kinds of work Pattern Composer knows by itself, with the names their programs, folders and hosts carry. They only
/// say what to look for: `WorkloadRules` decides what may be on the list. Pure.
struct WorkKind: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let symbol: String
    /// Said for you when you pick it, yours to change.
    let words: String
    let terms: [String]
    /// Words in your own sentence that mean this kind.
    let cues: [String]

    static let all: [WorkKind] = [
        .init(id: "apple", title: "iOS and Mac Apps", symbol: "apps.iphone", words: "I build iOS and Mac apps with Xcode and use simulators.",
              terms: ["coresimulator", "simulator", "simctl", "xcode", "xcodebuild", "xctest", "swiftpm", "swift-build", "sourcekit", "instruments", "testflight", "cocoapods"],
              cues: ["ios", "iphone", "ipad", "xcode", "swift", "simulator", "simulators", "watchos", "visionos", "cocoapods"]),
        .init(id: "android", title: "Android Apps", symbol: "candybarphone", words: "I build Android apps with Android Studio and its emulator.",
              terms: ["android", "gradle", "qemu-system", "emulator", "kotlin"], cues: ["android", "gradle", "kotlin", "emulator"]),
        .init(id: "web", title: "Web Development", symbol: "globe", words: "I build websites and web apps with Node.js.",
              terms: ["node_modules", "nodejs", "npm", "pnpm", "yarn", "vite", "webpack", "esbuild", "playwright", "chromium", "registry.npmjs.org"],
              cues: ["web", "website", "websites", "node", "nodejs", "npm", "react", "vue", "typescript", "javascript", "frontend"]),
        .init(id: "containers", title: "Containers", symbol: "shippingbox.fill", words: "I run containers with Docker.",
              terms: ["docker", "orbstack", "colima", "podman", "containerd", "lima", "buildkit"], cues: ["docker", "container", "containers", "orbstack", "podman", "colima"]),
        .init(id: "vm", title: "Virtual Machines", symbol: "macwindow.on.rectangle", words: "I run virtual machines on this Mac.",
              terms: ["parallels", "vmware", "virtualbox", "utm", "qemu", "virtualization", "vagrant"], cues: ["vm", "vms", "virtual", "parallels", "vmware", "virtualbox", "utm"]),
        .init(id: "devops", title: "DevOps", symbol: "infinity", words: "I do DevOps: clusters, deployments and pipelines.",
              terms: ["kubectl", "helm", "k9s", "argocd", "flux", "terraform", "ansible", "docker", "gitlab", "jenkins", "grafana", "prometheus"],
              cues: ["devops", "sre", "gitops", "pipeline", "pipelines", "deployment", "deployments", "cluster", "clusters", "cicd"]),
        .init(id: "cloud", title: "Cloud and Infrastructure", symbol: "cloud.fill", words: "I manage cloud infrastructure with Terraform and Kubernetes.",
              terms: ["terraform", "tofu", "kubectl", "helm", "k9s", "flux", "argocd", "awscli", "amazonaws", "gcloud", "ansible"],
              cues: ["cloud", "terraform", "kubernetes", "k8s", "kubectl", "helm", "aws", "gcp", "azure", "infrastructure", "ansible"]),
        .init(id: "python", title: "Python and Data", symbol: "chart.line.uptrend.xyaxis", words: "I write Python and work with data in notebooks.",
              terms: ["python", "pypi", "conda", "jupyter", "site-packages", "virtualenv", "poetry", "pythonhosted"], cues: ["python", "jupyter", "pandas", "conda", "notebook", "notebooks"]),
        .init(id: "systems", title: "Go, Rust and C++", symbol: "chevron.left.forwardslash.chevron.right", words: "I build software in Go, Rust and C++.",
              terms: ["golang", "go-build", "gopls", "cargo", "rustc", "rustup", "rust-analyzer", "cmake", "clang", "clangd", "ninja"], cues: ["golang", "rust", "cargo", "cmake", "clang"]),
        .init(id: "databases", title: "Databases", symbol: "cylinder.split.1x2.fill", words: "I run databases on this Mac for development.",
              terms: ["postgres", "mysql", "mariadb", "redis", "mongod", "mongodb", "clickhouse", "tableplus", "dbeaver"], cues: ["database", "databases", "postgres", "mysql", "redis", "mongodb", "sql"]),
        .init(id: "localai", title: "Local AI Models", symbol: "brain", words: "I run AI models on this Mac.",
              terms: ["ollama", "lm studio", "lmstudio", "huggingface", "llama", "comfyui", "diffusion"], cues: ["ollama", "llm", "llms", "huggingface", "models", "lmstudio"]),
        .init(id: "games", title: "Games", symbol: "gamecontroller.fill", words: "I make and play games on this Mac.",
              terms: ["unity", "unityhub", "unreal", "godot", "steam", "steamapps", "blender", "epicgames"], cues: ["game", "games", "gaming", "unity", "unreal", "godot", "steam"]),
        .init(id: "media", title: "Video and Audio", symbol: "film.stack", words: "I edit video and audio.",
              terms: ["final cut", "davinci", "resolve", "premiere", "after effects", "logic pro", "ableton", "ffmpeg", "handbrake", "obs"],
              cues: ["video", "audio", "film", "music", "podcast", "editing", "premiere", "davinci"]),
        .init(id: "design", title: "Design", symbol: "paintpalette.fill", words: "I design with Figma, Sketch and Adobe apps.",
              terms: ["figma", "sketch", "adobe", "photoshop", "illustrator", "creative cloud", "affinity", "lightroom"], cues: ["design", "figma", "sketch", "photoshop", "illustrator", "adobe"]),
    ]

    private static func split(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && !"-_.".contains($0) }
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
    }

    /// The kinds your own sentence is about.
    static func named(in text: String) -> [WorkKind] {
        let words = Set(split(text))
        return all.filter { k in !words.isDisjoint(with: k.cues) }
    }

    /// Words every such sentence has, which would match folders and programs of no kind at all.
    private static let chatter: Set<String> = ["this", "that", "them", "they", "with", "from", "have", "need", "needs", "want", "wants", "start", "started", "starting",
        "work", "working", "works", "make", "mark", "marked", "safe", "allow", "trust", "please", "patterns", "pattern", "using", "used", "uses", "also", "some", "sometimes",
        "every", "day", "daily", "now", "new", "development", "developer", "develop", "building", "build", "builds", "software", "write", "writing", "code", "coding", "project",
        "projects", "computer", "machine", "everything", "related", "connected", "what", "when", "where", "which", "will", "would", "just", "then", "into", "onto", "about",
        "apps", "engineer", "website", "websites", "play", "edit", "manage", "run", "running", "because", "their", "there", "our", "your", "mine", "are", "was", "for", "can", "all", "any", "not"]

    /// What to look for, without any AI: the names of the kinds you mean, and the words of your own that name something.
    static func terms(for text: String) -> [String] {
        let kinds = named(in: text), cues = Set(kinds.flatMap(\.cues))
        let own = split(text).filter { $0.count >= 4 && !chatter.contains($0) && !cues.contains($0) }
        return WorkloadRules.terms(own.prefix(6) + turns(kinds.map(\.terms)))
    }

    /// Each kind's first term, then each one's second: with only so many terms, the first kind can't take them all.
    static func turns(_ lists: [[String]]) -> [String] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { i < $0.count ? $0[i] : nil } }
    }

    /// New patterns of each kind. Each pattern's words are searched once for all kinds.
    static func counts(_ entries: [SignatureEntry]) -> [String: Int] {
        let wanted = all.map { ($0.id, WorkloadRules.terms($0.terms)) }
        var out: [String: Int] = [:]
        for e in entries {
            guard !Task.isCancelled else { break }
            let words = WorkloadRules.Words(e)
            for (id, terms) in wanted where words.have(terms) { out[id, default: 0] += 1 }
        }
        return out
    }
}
