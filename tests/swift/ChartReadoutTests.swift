import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// What the resource charts say over the drawing: the scale, where 100% is, whose band the pointer is on, its peak.
@MainActor @Suite struct ChartReadoutTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static func usage(_ lines: [(String, [Double])], cores: Int = 14) -> AssistantResult.Usage {
        let n = lines[0].1.count, zero = [Double](repeating: 0, count: n)
        return AssistantResult.Usage(by: "cpu", since: start, until: start.addingTimeInterval(Double(n) * 60), step: 60, cores: cores,
                                     times: (0..<n).map { start.addingTimeInterval((Double($0) + 0.5) * 60) },
                                     lines: lines.map { .init(name: $0.0, cpu: $0.1, memory: zero, disk: zero) })
    }

    @Test func theScaleNamesAHundredPercent() {
        typealias U = AssistantResult.Usage
        #expect(U.nicePercent(8) == 10 && U.nicePercent(30) == 100 && U.nicePercent(130) == 200 && U.nicePercent(1_150) == 1_200)
        let m = Self.usage([("a", [30, 130])], cores: 4).model("cpu", version: 1)
        #expect(m.marks(200) == [ChartMark(value: 100, words: "one core"), ChartMark(value: 200)])
        #expect(m.marks(400).map(\.value) == [100, 200, 300, 400] && m.marks(400).last?.words == "all 4 cores")
        #expect(m.marks(1_000).map(\.value) == [100, 400, 1_000])                              // 500 would sit on 400's words
        #expect(m.marks(10).map(\.value) == [5, 10] && m.marks(10).allSatisfy { $0.words.isEmpty })
    }

    @Test func thePointerReadsTheBandUnderIt() throws {
        let m = Self.usage([("low", [50, 100, 50]), ("high", [10, 60, 90])]).model("cpu", version: 1)
        let at = Self.start.addingTimeInterval(95)                                                // the second point: 100 and 60
        let low = try #require(m.reading(at, level: 0.25, lines: m.lines, top: 200)), high = m.reading(at, level: 0.7, lines: m.lines, top: 200)
        #expect(low.name == "low" && low.value == 100 && low.peak == 100 && low.peakAt == low.moment)
        #expect(high?.name == "high" && high?.value == 60 && high?.peak == 90 && high?.peakAt == m.dates[2])
        let all = m.reading(at, level: 0.95, lines: m.lines, top: 200)
        #expect(all?.name == nil && all?.value == 160 && all?.peak == 160 && all?.peakAt == m.dates[1])
        // Shown alone, it is the one wherever the pointer is.
        #expect(m.reading(at, level: 0.95, lines: [m.lines[1]], top: 100)?.name == "high")
        #expect(m.reading(nil, level: 0.5, lines: m.lines, top: 200) == nil)
    }

    @Test func theLineBelowZeroIsReadBelowZero() {
        func p(_ v: [Double]) -> [ResourcePoint] { v.enumerated().map { ResourcePoint(date: Self.start.addingTimeInterval(Double($0) * 10), series: "", value: $1) } }
        let m = ResourceCardModel(title: "Network", symbol: "", tint: .blue, lines: [ResourceLine(name: "a", color: .blue, points: p([10, 20]), sent: p([1, 5])),
                                                                                  ResourceLine(name: "b", color: .red, points: p([0, 0]), sent: p([4, 3]))],
                                  scale: { v, _ in v }, format: { "\($0)" }, detail: "", interval: 0, cadence: 10, empty: "", mirrored: true, window: 10, version: 1)
        #expect(m.marks(20).map(\.value) == [-20, 20])
        let r = m.reading(Self.start, level: -0.15, lines: m.lines, top: 20)
        #expect(r?.name == "b" && r?.sent == 4 && r?.peak == 4 && r?.below == true)
        #expect(m.reading(Self.start, level: 0.2, lines: m.lines, top: 20)?.name == "a")
    }

    /// Swift Charts decides which line is at the bottom of a stack. The readout has to agree with it.
    @Test func theFirstLineIsDrawnAtTheBottom() async throws {
        let usage = Self.usage([("first", [Double](repeating: 50, count: 6)), ("second", [Double](repeating: 50, count: 6))])
        let m = usage.model("cpu", version: 1), size = NSSize(width: 300, height: 118)
        let plot = ResourcePlot(model: m, lines: m.lines, stacked: true, top: 100, start: m.dates[0], end: m.dates[5], window: 300, focused: nil, hover: ChartHover())
        let picture = try await Self.draw(plot, size)
        func blue(_ y: CGFloat) throws -> Bool {                                              // systemBlue below, systemYellow above
            let c = try #require(picture.colorAt(x: picture.pixelsWide / 2 + 9, y: Int(y * CGFloat(picture.pixelsHigh) / size.height))?.usingColorSpace(.sRGB))
            return c.blueComponent > c.redComponent
        }
        #expect(try blue(75) && !blue(25))
    }

    static func draw(_ view: some View, _ size: NSSize) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)).hostwatchStyle())
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)       // never shown
        window.isReleasedWhenClosed = false
        window.contentView = host
        for _ in 0..<10 { host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        return picture
    }
}
