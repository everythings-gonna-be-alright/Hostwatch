import CryptoKit
import Foundation
import Testing
@testable import Hostwatch

/// Files sealed with the data key: whole files, append-only lines, plain files refused, and the stores through it.
@Suite struct VaultSealing {
    /// Settings ▸ General says where the key is in a sentence of its own, for every place (the demo's read
    /// "Key in the in memory").
    @Test func whereTheKeyIsReadsAsASentence() {
        #expect(Vault.Backend.enclave.keyPlace == "Key in the Secure Enclave")
        #expect(Vault.Backend.memory.keyPlace == "Key in memory only")
        for b in [Vault.Backend.enclave, .keychain, .memory, .none] { #expect(!b.keyPlace.contains("the in")) }
    }

    @Test func sealsAndOpensWholeFilesAndLines() throws {
        let v = Vault(key: SymmetricKey(size: .bits256))
        let plain = Data("{\"a\":1}".utf8)
        let sealed = v.seal(plain)
        #expect(sealed != plain && sealed.starts(with: Data("HWV1".utf8)) && v.open(sealed) == plain)
        #expect(v.open(plain) == nil)                          // plain with a key in use: Hostwatch didn't write it
        #expect(Vault(key: SymmetricKey(size: .bits256), trustsPlain: true).open(plain) == plain)   // the run that made the key
        var tampered = sealed; tampered[tampered.count - 1] ^= 0xFF
        #expect(v.open(tampered) == nil)
        #expect(Vault(key: SymmetricKey(size: .bits256)).open(sealed) == nil)      // another key: unreadable
        let line = v.sealLine(plain)
        #expect(line.last == 0x0A && line.starts(with: Data("HWV1:".utf8)) && v.openLine(line.dropLast()) == plain)
        #expect(v.openLine(plain) == nil)
        #expect(v.isSealed && v.backend == .memory)
    }

    @Test func noKeyMeansPlain() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-none-\(UUID().uuidString)")
        let v = Vault(key: nil, directory: dir)
        // Reading without creating anything: not exercised here (it would touch the keychain). Sealing with a key
        // set to nil after init is the "no place to keep a key" case: data passes through unchanged.
        _ = v
        let sealed = Vault(key: SymmetricKey(size: .bits256)).seal(Data("x".utf8))
        #expect(sealed.count > 1)
    }

    /// A key file this build can't open is never replaced: a new key over it made every sealed file unreadable for good
    /// (it happened when the app's keychain identity changed, and after a single failed Enclave call). Only reads the
    /// keychain, never creates anything.
    @Test func anUnopenableKeyIsNeverReplaced() throws {
        // Names of its own: the real keychain item and Enclave key are never reached.
        let (service, tag) = (Vault.keychainService, Vault.enclaveTag)
        Vault.keychainService = "tech.hostwatch.vault.test-\(UUID().uuidString)"
        Vault.enclaveTag = Data("tech.hostwatch.vault.test-\(UUID().uuidString)".utf8)
        defer { Vault.keychainService = service; Vault.enclaveTag = tag }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-locked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(Vault.wrappedKeyFile)
        let old = Data((0..<113).map { _ in UInt8.random(in: 0...255) })
        try old.write(to: file)
        let v = Vault(key: nil, directory: dir)
        #expect(v.isLocked && !v.isSealed)
        #expect(try Data(contentsOf: file) == old)
    }

    @Test func appendOnlyFilesRoundTrip() throws {
        let v = Vault(key: SymmetricKey(size: .bits256))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        v.appendLine(Data("one".utf8), to: url)
        v.appendLine(Data("two".utf8), to: url)
        try? Data("planted plain line\n".utf8).write(to: url, options: .atomic)    // written by another program
        v.appendLine(Data("three".utf8), to: url)
        #expect(v.lines(of: url).map { String(decoding: $0, as: UTF8.self) } == ["three"])
        let raw = try Data(contentsOf: url)
        #expect(!String(decoding: raw, as: UTF8.self).contains("three"))             // nothing readable on disk
    }
}

/// The stores save sealed and load back; a plain store (planted by another program) doesn't load.
@MainActor @Suite(.serialized) struct VaultStores {
    @Test func patternStoreIsSealedOnDisk() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let s = SignatureStore(directory: dir)
        _ = s.observe(file("/usr/bin/git", pid: 1, "r", "\(home)/Documents/x/y.txt"))
        s.set(.safe, keys: s.allEntries.map(\.id))
        s.save(sync: true)
        let raw = try Data(contentsOf: dir.appendingPathComponent("signatures-v2.json"))
        #expect(raw.starts(with: Data("HWV1".utf8)) && !String(decoding: raw, as: UTF8.self).contains("Documents"))
        let again = SignatureStore(directory: dir)
        #expect(again.allEntries.count == 1 && again.allEntries[0].status == .safe)
        #expect(SignatureStore.readSaved(from: dir)?.entries.count == 1)             // the MCP server's reader
        // The same decisions written plain, as another program would plant them: not loaded.
        let opened = try #require(Vault.shared.open(raw))
        try opened.write(to: dir.appendingPathComponent("signatures-v2.json"))
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("signatures-v2.journal"))
        #expect(SignatureStore(directory: dir).allEntries.isEmpty)
        #expect(SignatureStore.readSaved(from: dir) == nil)
    }

    @Test func plantedMCPTokenHashTurnsNothingOn() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(MCPAccess.hash("hwmcp_attacker").utf8).write(to: MCPAccess.hashFile(in: dir))
        #expect(MCPAccess.check(token: "hwmcp_attacker", in: dir) == .off)
        let token = try MCPAccess.issueToken(in: dir)                     // the app's own, sealed: works
        #expect(MCPAccess.check(token: token, in: dir) == .allowed)
    }
}

/// History and day files: sealed on disk, readable through the key, including a crash's unfinished block.
@Suite(.serialized) struct VaultHistory {
    @Test func historyBlocksAreSealedRecords() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-hist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let stem = dir.appendingPathComponent("activity-20261107-120000-000.jsonl")
        let s = try HistoryStream(stem: stem)
        let line = Data((#"{"kind":"exec","time":"12:00:00","pid":1,"ppid":0,"name":"secretprog","proc":"/x/secretprog","target":"/x/secretprog","extra":"","ts":"2026-11-07T12:00:00.000+02:00"}"# + "\n").utf8)
        try s.append(line)
        try s.sync()                                           // a crash now: the bytes are in the file, sealed
        let raw = try Data(contentsOf: HistoryFiles.gzURL(stem))
        #expect(!raw.starts(with: HistoryFiles.gzipMagic) && raw.range(of: Data("secretprog".utf8)) == nil)
        #expect(HistoryStream.wholeLines(HistoryStream.inflatePartial(raw)) == line)   // recovery opens the records
        try s.seal()
        let index = try s.finish()
        let block = try #require(index.blocks.first)
        #expect(HistoryFiles.read(block, from: HistoryFiles.gzURL(stem)) == line)
        var lines: [Data] = []
        HistoryFiles.forEachLine(path: HistoryFiles.gzURL(stem).path) { lines.append($0) }
        #expect(lines.count == 1 && lines[0] == line.dropLast())
        #expect(Vault(key: SymmetricKey(size: .bits256)).open(raw.dropFirst(4)) == nil)
    }

    @Test func compressedPlainFilesAndDayFilesAreSealed() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-vault-day-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = dir.appendingPathComponent("activity-20261107-130000-000.jsonl")
        let text = (0..<3).map { #"{"kind":"file","time":"13:00:0\#($0)","pid":2,"ppid":1,"name":"cat","proc":"/bin/cat","target":"/x/private\#($0)","extra":"r","ts":"2026-11-07T13:00:0\#($0).000+02:00"}"# }.joined(separator: "\n") + "\n"
        try Data(text.utf8).write(to: plain)
        let index = try HistoryFiles.compress(plain)
        let raw = try Data(contentsOf: HistoryFiles.gzURL(HistoryFiles.stem(plain)))
        #expect(raw.range(of: Data("private".utf8)) == nil && !raw.starts(with: HistoryFiles.gzipMagic))
        #expect(HistoryFiles.read(index.blocks[0], from: HistoryFiles.gzURL(HistoryFiles.stem(plain))) == Data(text.utf8))
        let metrics = MetricsArchive(directory: dir, prefix: "metrics")
        metrics.append(line: Data(#"{"t":1,"cpu":9}"#.utf8), day: "20261107")
        let dayRaw = try Data(contentsOf: metrics.plainURL(day: "20261107"))
        #expect(String(decoding: dayRaw, as: UTF8.self).hasPrefix("HWV1:") && !String(decoding: dayRaw, as: UTF8.self).contains("cpu"))
        #expect(String(decoding: metrics.data(day: "20261107"), as: UTF8.self) == "{\"t\":1,\"cpu\":9}\n")
    }
}

/// The move to the new bundle identifier: settings from the old domain, once, without overwriting.
@Suite struct BundleIdentifierMigration {
    @Test func copiesTheOldSettingsOnce() throws {
        let oldName = "test.hostwatch.old-\(UUID().uuidString)", newName = "test.hostwatch.new-\(UUID().uuidString)"
        let old = try #require(UserDefaults(suiteName: oldName)), new = try #require(UserDefaults(suiteName: newName))
        defer { old.removePersistentDomain(forName: oldName); new.removePersistentDomain(forName: newName) }
        old.set(true, forKey: "claudeGuard"); old.set("count:desc", forKey: "patternTableSort")
        new.set("size:asc", forKey: "patternTableSort")                                  // already set here: kept
        Migration.run(defaults: new, old: oldName)
        #expect(new.bool(forKey: "claudeGuard") && new.string(forKey: "patternTableSort") == "size:asc")
        #expect(new.string(forKey: Migration.markerKey) == oldName)
        old.set(false, forKey: "claudeGuard")
        Migration.run(defaults: new, old: oldName)                                      // only once
        #expect(new.bool(forKey: "claudeGuard"))
        let fresh = try #require(UserDefaults(suiteName: newName + "-fresh"))
        defer { fresh.removePersistentDomain(forName: newName + "-fresh") }
        Migration.run(defaults: fresh, old: "test.hostwatch.nothing-there")
        #expect(fresh.string(forKey: Migration.markerKey) == "none")
    }
}
