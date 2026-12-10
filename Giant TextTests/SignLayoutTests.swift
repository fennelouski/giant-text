import XCTest
@testable import Giant_Text

final class SignLayoutTests: XCTestCase {
    private func fit(_ text: String, _ size: CGSize, tracking: CGFloat = 0, animated: Bool = false) -> SignLayout {
        SignLayout.fit(SignLayoutInput(text: text, viewport: size, serif: false,
            bold: true, italic: false, tracking: tracking, animated: animated), budget: .seconds(1)) ?? SignLayout(lines: [], size: 0)
    }

    func testBalancedRowsAcrossViewportShapes() {
        let sign = "PLEASE BRING THE BLUE NOTEBOOK TO THE FRONT DESK"
        for size in [CGSize(width: 1920, height: 1080), CGSize(width: 1280, height: 720),
                     CGSize(width: 980, height: 260), CGSize(width: 390, height: 840),
                     CGSize(width: 320, height: 480), CGSize(width: 367, height: 310),
                     CGSize(width: 90, height: 240)] {
            let result = fit(sign, size)
            XCTAssertEqual(result.lines.joined(separator: " "), sign)
            XCTAssertTrue(result.lines.allSatisfy { (12...30).contains($0.count) }, "\(result.lines)")
            XCTAssertTrue(result.size.isFinite && result.size > 0)
            XCTAssertLessThanOrEqual(fit(sign, size, tracking: 30, animated: true).size, result.size)
        }
    }

    func testFittingDoesNotDropShortSignsLongWordsOrLargePastes() {
        let viewport = CGSize(width: 390, height: 840)
        XCTAssertEqual(fit("Hello 👋🏽", viewport).lines, ["Hello 👋🏽"])
        let word = String(repeating: "W", count: 38)
        XCTAssertEqual(fit(word, viewport).lines, [word])
        let medium = Array(repeating: "MARK EVERY LINE", count: 16).joined(separator: " ")
        let long = fit(medium, viewport, tracking: 30)
        XCTAssertGreaterThanOrEqual(long.lines.count, 4)
        XCTAssertEqual(long.lines.joined(separator: " "), medium)
        let vast = Array(repeating: "keep all the text", count: 240).joined(separator: " ")
        XCTAssertEqual(fit(vast, viewport).lines.joined(separator: " "), vast)
        XCTAssertTrue(fit("  \n  ", viewport).lines.isEmpty)
    }

    func testAuthoredBreaksThatMeetTheRulesStayInPlace() {
        let sign = "BRING THE NOTEBOOK\nTO THE FRONT DESK"
        let viewport = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(fit(sign, viewport).lines, ["BRING THE NOTEBOOK", "TO THE FRONT DESK"])
        let shortLastLine = fit("BRING THE BLUE NOTEBOOK TO THE FRONT\nDESK", viewport)
        XCTAssertTrue(shortLastLine.lines.allSatisfy { (12...30).contains($0.count) })
    }

    func testImpossibleWordBoundaryFallsBackToBalancedGraphemes() {
        let viewport = CGSize(width: 1920, height: 1080)
        let word = String(repeating: "a", count: 29)
        let sign = word + " in"
        let split = fit(sign, viewport)
        XCTAssertTrue(split.lines.allSatisfy { (12...30).contains($0.count) })
        XCTAssertEqual(split.lines.joined(), sign)
        let longWord = String(repeating: "w", count: 38)
        XCTAssertEqual(fit(longWord + " to", viewport).lines, [longWord + " to"])
    }

    func testExpiredBudgetSkipsRefinement() {
        let text = Array(repeating: "one two three 👩🏽‍🚀", count: 150).joined(separator: " ")
        let input = SignLayoutInput(text: text, viewport: CGSize(width: 390, height: 840),
            serif: false, bold: false, italic: false, tracking: 0, animated: false)
        XCTAssertNil(SignLayout.fit(input, budget: .zero))
    }

    func testPastedTextUsesBoundedSearchAndPreservesContents() async throws {
        let text = (0..<95).map { "word\($0) wide thin" }.joined(separator: " ")
        let input = SignLayoutInput(text: text, viewport: CGSize(width: 390, height: 840),
            serif: false, bold: false, italic: false, tracking: 0, animated: false)
        let clock = ContinuousClock()
        let start = clock.now
        let result = try XCTUnwrap(SignLayout.fit(input))
        XCTAssertEqual(result.lines.joined(separator: " "), text)
        XCTAssertLessThan(start.duration(to: clock.now), .milliseconds(250))
        let refined = await SignLayout.refine(input)
        XCTAssertEqual(refined?.lines.joined(separator: " "), text)
    }

    func testCancelledLayoutCanStopBeforeSearch() async {
        let input = SignLayoutInput(text: "this should not be laid out", viewport: CGSize(width: 390, height: 840),
            serif: false, bold: false, italic: false, tracking: 0, animated: false)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return SignLayout.fit(input, budget: .seconds(1))
        }
        let result = await task.value
        XCTAssertNil(result)
    }

    func testMeasuredGlyphWidthChangesSize() {
        let viewport = CGSize(width: 560, height: 900)
        XCTAssertLessThan(fit("WWWWWWWWWWWW", viewport).size, fit("iiiiiiiiiiii", viewport).size)
    }
}
