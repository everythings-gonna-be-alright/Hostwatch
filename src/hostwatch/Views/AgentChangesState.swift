import Foundation
import SwiftUI

/// Files a session changed, read from the disk and git in the background.
@MainActor
final class AgentChangesState: ObservableObject {
    @Published private(set) var changes: [AgentChange] = []
    /// The first look at this session isn't done yet.
    @Published private(set) var looking = true
    @Published var selected: String?
    /// You picked the file here: the other views open on it. The first one is only picked for you.
    private(set) var yours = false
    /// A file to select once the list is read.
    private var wish: String?
    /// Build output and files back as they were: folded.
    @Published var quietOpen = false
    @Published private(set) var diff: LineDiff?
    /// Why there is no difference to show, in words.
    @Published private(set) var noDiff: String?
    /// Every changed file's difference in one scroll, as `git diff` prints it, instead of one file beside the list.
    /// Kept between launches.
    @Published var allFiles = UserDefaults.standard.bool(forKey: AgentChangesState.allFilesKey) {
        didSet { UserDefaults.standard.set(allFiles, forKey: Self.allFilesKey) }
    }
    nonisolated static let allFilesKey = "agentChangesAllFiles"
    /// All Files: each file's difference or why there is none, and the files you folded.
    @Published private(set) var diffs: [String: LineDiff] = [:]
    @Published private(set) var noDiffs: [String: String] = [:]
    @Published var folded: Set<String> = []
    /// What each file's count and difference were made from: a file is compared again only when it changed.
    private var counted: [String: Counted] = [:]
    private var made: [String: String] = [:]
    private var session: Int?

    func pick(_ id: String?) { selected = id; yours = id != nil }
    func show(_ path: String) { wish = path }

    /// What the next look reads, and the looks in progress.
    private var next: (writes: [AgentWrite], session: AgentSession)?
    private var looks: Task<Void, Never>?

    /// Looks at these files, again whenever it is told of new ones while one look runs. A look is never cut short by
    /// the next: a busy agent writes several times a second, and the list stayed empty for as long as it worked.
    func follow(_ writes: [AgentWrite], session s: AgentSession, pause: TimeInterval = 2) {
        if session != s.id {
            looks?.cancel(); looks = nil
            session = s.id; changes = []; looking = true; selected = nil; yours = false; diff = nil; noDiff = nil
            counted = [:]; made = [:]; diffs = [:]; noDiffs = [:]; folded = []
        }
        grant()
        next = (writes, s)
        guard looks == nil else { return }
        looks = Task { [weak self] in
            while let self, let n = self.next {
                self.next = nil
                let began = Date()
                await self.load(n.writes, session: n.session)
                // Git runs for each look: the more it takes, the longer the rest, up to ten seconds. A look slowed by a
                // busy Mac must not leave the list old for minutes.
                try? await Task.sleep(for: .seconds(min(max(pause, Date().timeIntervalSince(began) * 5), pause * 5)))
                if Task.isCancelled { return }
            }
            self?.looks = nil
        }
    }

    private func load(_ writes: [AgentWrite], session s: AgentSession) async {
        let project = s.cwd, since = s.started, known = counted
        let (found, fresh) = await Task.detached(priority: .userInitiated) {
            Self.counted(AgentChanges.resolve(writes, project: project, since: since), known: known)
        }.value
        guard !Task.isCancelled, session == s.id else { return }
        counted = fresh
        if found != changes { changes = found }
        looking = false
        grant()
        if selected.map({ id in !found.contains { $0.id == id } }) ?? true {
            selected = found.first { $0.state != .same && $0.state != .ignored }?.id
        }
    }

    private func grant() {
        guard let path = wish, changes.contains(where: { $0.path == path }) else { return }
        if let c = changes.first(where: { $0.path == path }), c.state == .same || c.state == .ignored { quietOpen = true }
        selected = path
        wish = nil
    }

    // MARK: Counting

    struct Counted: Sendable {
        let key: String
        let added: Int?
        let removed: Int?
    }

    /// Files counted per look at most: a session that rewrote a whole tree still gets its list at once.
    nonisolated static let countLimit = 300

    /// What a file's count is made from: its state, the commit it is compared with, and its size and time on disk.
    nonisolated static func key(_ c: AgentChange) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: c.path)
        let time = (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(c.state.rawValue)|\(c.base ?? "")|\((a?[.size] as? Int) ?? -1)|\(time)"
    }

    /// Each changed file's lines added and removed, counted again only for a file that changed since: a busy agent
    /// sees its figures move while it writes.
    nonisolated static func counted(_ list: [AgentChange], known: [String: Counted], git: GitReader? = GitReader(),
                                    limit: Int = countLimit) -> ([AgentChange], [String: Counted]) {
        var out = list, fresh: [String: Counted] = [:], done = 0
        for i in out.indices where out[i].changed {
            let c = out[i], key = key(c)
            let n: Counted
            if let old = known[c.id], old.key == key {
                n = old
            } else if done < limit {
                done += 1
                let made = (try? sides(c, git: git).get()).flatMap { s in LineDiff.count(old: s.old, new: s.new) }
                n = Counted(key: key, added: made?.added, removed: made?.removed)
            } else { continue }
            fresh[c.id] = n
            out[i].added = n.added
            out[i].removed = n.removed
        }
        return (out, fresh)
    }

    // MARK: Differences

    /// Files All Files shows in full: a longer list says the rest are in One File.
    nonisolated static let allLimit = 60

    /// Every changed file's difference, for All Files: made again only for the files that changed since.
    func loadAll(_ list: [AgentChange]) async {
        let wanted = list.filter(\.changed).prefix(Self.allLimit).map { ($0, Self.key($0)) }
        let todo = wanted.filter { made[$0.0.id] != $0.1 }
        guard !todo.isEmpty else { return }
        let results = await Task.detached(priority: .userInitiated) { todo.map { (c, key) in (c.id, key, Self.diff(c)) } }.value
        guard !Task.isCancelled else { return }
        var d = diffs, why = noDiffs
        for (id, key, (diff, reason)) in results {
            made[id] = key
            d[id] = diff
            why[id] = reason
        }
        if d != diffs { diffs = d }
        if why != noDiffs { noDiffs = why }
    }

    func loadDiff(_ c: AgentChange?) async {
        guard let c else { diff = nil; noDiff = nil; return }
        let (made, why) = await Task.detached(priority: .userInitiated) { Self.diff(c) }.value
        guard !Task.isCancelled else { return }
        if made != diff { diff = made }
        noDiff = why
    }

    nonisolated static func diff(_ c: AgentChange, git: GitReader? = GitReader()) -> (LineDiff?, String?) {
        let s: (old: Data, new: Data)
        switch sides(c, git: git) {
        case .success(let both): s = both
        case .failure(let no): return (nil, no.words)
        }
        guard let d = LineDiff.make(old: s.old, new: s.new, name: c.path) else { return (nil, "Not a text file, or too long to compare.") }
        return d.lines.isEmpty ? (nil, "The same text as before.") : (d, nil)
    }

    struct NoSides: Error {
        let words: String
    }

    /// The text before the session (git's, at the commit it started from) and the text now.
    nonisolated static func sides(_ c: AgentChange, git: GitReader?) -> Result<(old: Data, new: Data), NoSides> {
        var old = Data()
        if let repo = c.repo, let base = c.base, c.state == .edited || c.state == .deleted {
            guard let data = git?.contents(String(c.path.dropFirst(repo.count + 1)), at: base, in: repo) else {
                return .failure(NoSides(words: "Git has no earlier version to compare with."))
            }
            old = data
        } else if c.state == .edited {
            return .failure(NoSides(words: "This file isn't in a git repository, so there is no earlier version to compare with."))
        }
        var new = Data()
        if c.state != .deleted {
            guard let data = AgentChanges.contents(c.path) else { return .failure(NoSides(words: "The file is too large to show, or can't be read.")) }
            new = data
        } else if c.repo == nil {
            return .failure(NoSides(words: "The file is gone, and it wasn't in a git repository."))
        }
        guard old.count <= AgentChanges.sizeLimit else { return .failure(NoSides(words: "Not a text file, or too long to compare.")) }
        return .success((old, new))
    }
}

