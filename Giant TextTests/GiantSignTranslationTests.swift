#if os(iOS)
import XCTest
import Translation
@testable import Giant_Text

@MainActor
private final class FakeSignTranslationEngine: SignTranslationEngine {
    var canPrewarm = true
    var calls: [(String, String)] = []
    var delay: Duration = .milliseconds(5)
    var ignoreCancellation = false
    func languages() async -> [String] { ["en", "es", "nl", "de"] }
    func availability(from: String, to: String) async -> SignLanguageStatus {
        switch to { case "es", "nl": return .installed; case "de": return .supported; default: return .unsupported }
    }
    func translateInstalled(_ text: String, from: String, to: String) async throws -> String {
        calls.append((text, to))
        do { try await Task.sleep(for: delay) } catch { if !ignoreCancellation { throw error } }
        return "[\(to)]\(text)"
    }
}

@MainActor
final class GiantSignTranslationTests: XCTestCase {
    private func model(_ engine: FakeSignTranslationEngine, debounce: Duration = .milliseconds(25)) -> GiantSignTranslation {
        GiantSignTranslation(engine: engine, debounce: debounce, defaults: UserDefaults(suiteName: "giantTranslationTest.\(UUID())")!)
    }
    func testSegmentsPreserveNumbersLineBreaksAndEdgeWhitespace() {
        let source = "  Gate 0012\r\n\nBus +0031-0098\t\n 09:00  "
        let parts = SignTextSegments.split(source)
        XCTAssertEqual(parts.map(\.text).joined().utf8.elementsEqual(source.utf8), true)
        XCTAssertEqual(parts.filter(\.translate).map(\.text), ["Gate", "Bus"])
        XCTAssertEqual(SignTextSegments.reconstruct(parts, translated: ["Puerta", "Autobús"]), "  Puerta 0012\r\n\nAutobús +0031-0098\t\n 09:00  ")
    }
    func testPrewarmOnlyInstalledAndCachesCurrentGeneration() async throws {
        let engine = FakeSignTranslationEngine(), model = model(engine)
        let original = "  This is the original sign.\n0012\n"
        model.updateOriginal(original); model.chooseSource("en")
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(Set(engine.calls.map { $0.1 }), ["es", "nl"])
        XCTAssertEqual(engine.calls.count, 2)
        model.toggle()
        XCTAssertEqual(model.preview?.text, "[es]" + original)
        XCTAssertEqual(engine.calls.count, 2)
        model.toggle()
        XCTAssertNil(model.preview)
        model.toggle()
        XCTAssertEqual(model.preview?.text, "[es]" + original)
        XCTAssertEqual(engine.calls.count, 2)
        model.suspend()
    }
    func testDebounceAndStaleResultsCannotReplaceNewGeneration() async throws {
        let engine = FakeSignTranslationEngine(); engine.delay = .milliseconds(100); engine.ignoreCancellation = true
        let model = model(engine, debounce: .milliseconds(35))
        model.updateOriginal("First message"); model.chooseSource("en")
        try await Task.sleep(for: .milliseconds(5))
        model.updateOriginal("Second message")
        try await Task.sleep(for: .milliseconds(65))
        XCTAssertEqual(engine.calls.first?.0, "Second message")
        model.updateOriginal("Third message\n0012")
        try await Task.sleep(for: .milliseconds(280))
        model.toggle()
        XCTAssertEqual(model.preview?.text, "[es]Third message\n0012")
        XCTAssertFalse(engine.calls.contains { $0.0 == "First message" })
        model.suspend()
    }
    func testOlderOSDefersAndManualSourceAndPickerAvailability() async throws {
        let engine = FakeSignTranslationEngine(); engine.canPrewarm = false
        let model = model(engine)
        model.updateOriginal("Hi")
        model.toggle()
        XCTAssertTrue(model.showingPicker)
        XCTAssertNil(model.detectedSource)
        model.chooseSource("en")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.status("es"), .installed)
        XCTAssertEqual(model.status("de"), .supported)
        XCTAssertEqual(model.status("en"), .unsupported)
        XCTAssertEqual(engine.calls.count, 0)
        model.chooseTarget("es")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(model.configuration)
        XCTAssertEqual(engine.calls.count, 0)
        model.updateOriginal("Pasted replacement\n007")
        XCTAssertNil(model.configuration); XCTAssertNil(model.preview)
        model.suspend()
    }
    func testAppleInstalledTranslationIfAvailable() async throws {
        let engine = AppleSignTranslationEngine()
        let languages = await engine.languages()
        print("Native Apple Translation supported languages: \(languages.sorted())")
        let status = await engine.availability(from: "en", to: "es")
        print("Native English to Spanish availability: \(status)")
        try XCTSkipUnless(engine.canPrewarm && status == .installed, "No already-installed English/Spanish models; no model downloads in test")
        let result = try await engine.translateInstalled("Please wait here.\n0012", from: "en", to: "es")
        XCTAssertTrue(result.hasSuffix("\n0012"))
        XCTAssertNotEqual(result, "Please wait here.\n0012")
    }
}
#endif
