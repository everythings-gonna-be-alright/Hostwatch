import Foundation
import Testing
@testable import Hostwatch

/// Secret formats the first rules missed, and the everyday text that must come through unchanged. The collector's
/// masked lines become pattern text (patterns are keys), so a false positive on the history side would orphan
/// decisions: the negatives are checked with both markers.
@Suite struct SecretFormats {
    // Built at runtime so this file doesn't contain anything that looks like a real credential.
    static let r40 = "Zq7Lm2Xp9Rt4Vb8Nc3Kd6Hf1Jg5Ws0Ye2Ua7Io4P"            // 40 mixed characters
    static let stripeLive = "sk_" + "live_" + String(r40.prefix(24))
    static let stripeTest = "sk_" + "test_" + String(r40.prefix(24))
    static let stripeRestricted = "rk_" + "live_" + String(r40.prefix(24))
    static let stripeWebhook = "whsec_" + String(r40.prefix(32))
    static let openAI = "sk-" + "proj-" + r40 + "_" + r40
    static let anthropic = "sk-" + "ant-api03-" + r40 + "-" + r40
    static let githubFine = "github_" + "pat_" + "11ABCDEFG0" + String(r40.prefix(30))
    static let googleOAuth = "ya29" + "." + "a0AfB_" + r40
    static let slackApp = "xapp-" + "1-A0123456789-" + String(r40.prefix(30))
    static let slackHookPath = "T0123ABCD/B0456EFGH/" + String(r40.prefix(24))
    static let discordHook = "123456789012345678/" + r40 + "-" + String(r40.prefix(20))
    static let awsSecret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCY" + "EXAMPLEKEY"

    static let rules: [(String, String)] = [
        ("curl https://api.stripe.com/v1/charges -u \(stripeLive):", String(stripeLive.dropFirst(8))),
        ("STRIPE_KEY=\(stripeTest) npm test", String(stripeTest.dropFirst(8))),
        ("stripe listen --api-key \(stripeRestricted)", String(stripeRestricted.dropFirst(8))),
        ("node verify.js \(stripeWebhook)", String(stripeWebhook.dropFirst(6))),
        ("openai api models.list \(openAI)", r40),
        ("claude-cli \(anthropic)", r40),
        ("gh auth login --with-token \(githubFine)", String(githubFine.dropFirst(11))),
        ("curl -H 'X-Goog-Token \(googleOAuth)' https://www.googleapis.com/drive/v3/files", r40),
        ("slack-cli connect \(slackApp)", String(r40.prefix(30))),
        ("curl -X POST https://hooks.slack.com/services/\(slackHookPath) -d '{}'", String(r40.prefix(24))),
        ("curl https://discord.com/api/webhooks/\(discordHook)", r40),
        ("docker login -u me -p hunter2x registry.example.com", "hunter2x"),
        ("podman login quay.io --username me -p hunter2x", "hunter2x"),
        ("PGPASSWORD=hunter2x psql -h db -U app", "hunter2x"),
        ("MYSQL_PWD=hunter2x mysql -u root", "hunter2x"),
        ("aws configure set aws_secret_access_key \(awsSecret)", awsSecret),
        ("aws configure set aws_session_token \(r40)", r40),
        ("npm config set //registry.npmjs.org/:_authToken \(r40)", r40),
    ]

    @Test(arguments: rules)
    func masked(_ line: String, _ secret: String) {
        for marker in [Secrets.historyMarker, Secrets.aiMarker] {
            let out = Secrets.mask(line, marker: marker)
            #expect(!out.contains(secret), "\(out)")
            #expect(out.contains(marker), "\(out)")
        }
    }

    /// A key passed as a plain argument, which no rule names: only what goes to an AI loses it.
    static let bare: [String] = [
        "deploy-tool push \(r40)",
        "myclient --region eu \(awsSecret)",
        "curl https://api.example.com/v1/items -H 'X-Custom: \(r40)'",
        "export SOMETHING_UNNAMED=\(r40)",
        "runner \"\(r40)\"",
    ]

    @Test(arguments: bare)
    func bareRandomTokensAreMaskedForAI(_ line: String) {
        let out = Secrets.mask(line)
        #expect(!out.contains(Self.r40) && !out.contains(Self.awsSecret), "\(out)")
        #expect(out.contains(Secrets.aiMarker))
    }

    /// Fixed-seed random keys: nearly all are caught, and names built from words and numbers never are.
    @Test func randomKeysAreCaughtAndNamesAreNot() {
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ n: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(n))
        }
        let base62 = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        var caught = 0
        for _ in 0..<1000 {
            let key = String((0..<32).map { _ in base62[next(base62.count)] })
            if Secrets.looksRandom(key) { caught += 1 }
        }
        #expect(caught >= 980, "caught \(caught) of 1000")

        let words = ["Hostwatch", "Package", "Tests", "Release", "Process", "Network", "Firewall", "Monitor", "Helper",
                     "Service", "Agent", "Build", "Debug", "Signing", "Updater", "Daemon"]
        for _ in 0..<1000 {
            var name = ""
            while name.count < 24 { name += words[next(words.count)] }
            name += String(next(10_000))
            #expect(!Secrets.looksRandom(name), "\(name)")
        }
    }

    @Test func historyKeepsBareTokensAsTheyWere() {
        // The history side stays rule-only: what it masks becomes pattern text.
        let line = "deploy-tool push \(Self.r40)"
        #expect(Secrets.mask(line, marker: Secrets.historyMarker) == line)
    }

    static let ordinary: [String] = [
        "docker login --password-stdin registry.example.com",
        "docker run -p 8080:80 -p 4430:443 nginx",
        "ssh -p 2222 builder@ci.internal",
        "git checkout 3c9cf4f1a2b3c4d5e6f708192a3b4c5d6e7f8091",
        "git show 3c9cf4f1",
        "shasum -a 256 => 9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
        "codesign -dv --verbose=4 cdhash=4b1c0e6c8a9d2f3e5a7b9c1d3e5f7a9b2c4d6e8f",
        "uuidgen => 3F2504E0-4F89-41D3-9A0C-0305E82C3301",
        "open /Users/me/Library/Containers/com.apple.mail/Data/Library/Mail/V10/4C9E2D1A-8B7F-4E3A-9C1D-2B3A4C5D6E7F",
        "/opt/homebrew/Cellar/openssl@3/3.4.0/bin/openssl version",
        "/opt/homebrew/Cellar/python@3.13/3.13.1/Frameworks/Python.framework/Versions/3.13/bin/python3.13 -m pip",
        "/Users/me/Library/Developer/Xcode/DerivedData/Hostwatch-abcdefghijklmnopqrstuvwxyz/Build/Products",
        "/Users/me/Documents/ProcessHUD/.build/arm64-apple-macosx/debug/HostwatchPackageTests.xctest",
        "swift build -c release --arch arm64 --arch x86_64 -Xswiftc -enable-testing",
        "echo aGVsbG8gd29ybGQgZnJvbSBhIGJ1aWxkIHNjcmlwdA== | base64 -d",
        "python3 -c \"exec(base64.b64decode('aW1wb3J0IG9zOyBvcy5zeXN0ZW0oInVuYW1lIC1hIik='))\"",
        "npm install left-pad@1.3.0 --integrity sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQhHSNeiNVb9jA6uqbwr1y9dx2XrUCLB9JzK8EHqTL9uXTxA==",
        "nslookup d2a8x3k9m7v1q4.cloudfront.net",
        "curl https://objects.githubusercontent.com/github-production-release-asset-2e65be/123456789/abc",
        "xcrun notarytool submit Hostwatch-0.26.0.zip --keychain-profile hostwatch-notary --wait",
        "launchctl print gui/501/tech.hostwatch.app",
        "kubectl get pods -n kube-system -o wide --field-selector spec.nodeName=ip-10-0-1-23",
        "max-tokens=4096 temperature=0.2",
        "/usr/libexec/xpcproxy com.apple.WebKit.WebContent.0123ABCD-4567-89EF-0123-456789ABCDEF",
        "brew install --cask visual-studio-code",
        "git log --format=%H%x09%an%x09%s -- src/hostwatch/Events/Secrets.swift",
    ]

    @Test(arguments: ordinary)
    func ordinaryTextIsUntouched(_ line: String) {
        for marker in [Secrets.historyMarker, Secrets.aiMarker] {
            #expect(Secrets.mask(line, marker: marker) == line)
        }
    }
}
