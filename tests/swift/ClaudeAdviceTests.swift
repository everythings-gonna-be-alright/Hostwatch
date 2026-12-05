import Foundation
import Testing
@testable import Hostwatch

/// Claude's advice in a connection question reads as parts (the answer it suggests, the program, the destination, the
/// risks), not as a block of text under a second AI box.
@Suite struct ClaudeAdviceParts {
    static let answer = """
    VERDICT: SUSPICIOUS
    RISK: 45

    **Advice:** **Block**, unless you ran this curl yourself. It fetches an unfamiliar site without encryption.

    **Program:** Apple's signed command-line downloader, started from your terminal.

    **Destination:** testua.com, a small site hosted on Amazon EC2.

    **Risks:**
    - Unencrypted traffic.
    - Unknown site
    * **Could fetch a script**
    """

    @Test func theAskedShapeSplitsIntoParts() {
        let a = ClaudeAdvice.parse(FirewallAdviceView.body(of: Self.answer))
        #expect(a.suggests == .block)
        #expect(a.why == "Unless you ran this curl yourself. It fetches an unfamiliar site without encryption.")
        #expect(a.program == "Apple's signed command-line downloader, started from your terminal.")
        #expect(a.destination == "testua.com, a small site hosted on Amazon EC2.")
        #expect(a.risks == ["Unencrypted traffic", "Unknown site", "Could fetch a script"])
    }

    @Test func otherStylingOfTheSameShape() {
        let a = ClaudeAdvice.parse("""
        ## Advice: Allow. It's Apple's own update service.
        Program: softwareupdated, signed by Apple,
        running as root.
        Risks: none worth noting.
        """)
        #expect(a.suggests == .allow && a.why == "It's Apple's own update service.")
        #expect(a.program == "softwareupdated, signed by Apple, running as root.")
        #expect(a.risks == ["none worth noting"])
    }

    @Test func anAnswerVerbKeepsItsSentence() {
        #expect(ClaudeAdvice.parse("**Advice:** Allow it if you started this download.").suggests == .allow)
        #expect(ClaudeAdvice.parse("**Advice:** Allow it if you started this download.").why == "Allow it if you started this download.")
        #expect(ClaudeAdvice.parse("**Advice:** Blocking is safer here.").suggests == nil)
    }

    @Test func aStreamingAnswerShowsWhatHasCome() {
        let a = ClaudeAdvice.parse("**Advice:** **Block**, unless you ran")
        #expect(a.suggests == .block && a.why == "Unless you ran" && a.program.isEmpty && a.hasShape)
    }

    @Test func freeTextHasNoShape() {
        #expect(!ClaudeAdvice.parse("I can't tell much from this. The program looks ordinary.").hasShape)
    }

    @Test func theOnDeviceViewIsOneLine() {
        let local = LocalVerdict(verdict: .suspicious, confidence: .medium, reason: "")
        #expect(FirewallAdviceView.onDevice(local, claude: .suspicious) == "On-device AI also thought it suspicious (medium confidence)")
        #expect(FirewallAdviceView.onDevice(local, claude: .safe) == "On-device AI thought it suspicious (medium confidence)")
        #expect(FirewallAdviceView.onDevice(LocalVerdict(verdict: .unknown, confidence: .low, reason: ""), claude: nil)
                == "On-device AI wasn't sure (low confidence)")
        #expect(FirewallAdviceView.onDevice(nil, claude: .safe) == nil)
    }
}
