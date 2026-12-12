import SwiftUI
import Testing
@testable import Hostwatch

/// Pattern Composer beside Classify with AI: one height at both sizes, so the toolbar reads as one row.
@MainActor @Suite struct CapsuleActionStyleTests {
    @Test(arguments: [ControlSize.small, .regular]) func asTallAsTheAIButton(size: ControlSize) {
        func fit(_ v: some View) -> CGSize { NSHostingController(rootView: v.controlSize(size).fixedSize()).sizeThatFits(in: CGSize(width: 1000, height: 1000)) }
        let ai = fit(AIGlowButton(title: "Classify with AI") {})
        let composer = fit(Button {} label: { HStack(spacing: 6) { Image(systemName: "checklist"); Text("Pattern Composer") } }.buttonStyle(CapsuleActionStyle()))
        #expect(ai.height == composer.height)
    }
}
