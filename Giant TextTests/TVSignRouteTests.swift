import XCTest
@testable import Giant_Text

final class TVSignRouteTests: XCTestCase {
    func testResumeWindowKeepsMainScreenAtExactBoundary() {
        let now: TimeInterval = 1_700_000_000
        for route in [TVSignRoute.preview, .display, .editor] {
            XCTAssertEqual(TVSignRoute.restored(lastOpened: now - 64_800, saved: route.rawValue, now: now), route)
            XCTAssertEqual(TVSignRoute.restored(lastOpened: now - 64_801, saved: route.rawValue, now: now), .preview)
        }
    }

    func testInvalidOrFutureTimestampAndUnknownRouteUsePreview() {
        let now: TimeInterval = 1_700_000_000
        XCTAssertEqual(TVSignRoute.restored(lastOpened: 0, saved: "display", now: now), .preview)
        XCTAssertEqual(TVSignRoute.restored(lastOpened: now + 1, saved: "display", now: now), .preview)
        XCTAssertEqual(TVSignRoute.restored(lastOpened: now - 1, saved: "bogus", now: now), .preview)
    }

    func testBothRemoteInputsCanUseSameToggle() {
        XCTAssertEqual(TVSignRoute.preview.remoteToggle, .display)
        XCTAssertEqual(TVSignRoute.display.remoteToggle, .editor)
        XCTAssertEqual(TVSignRoute.editor.remoteToggle, .display)
    }

    #if os(tvOS)
    func testOnlyApprovedPublicMediaOriginIsAdmitted() {
        XCTAssertTrue(TVStockPhoto.publishedPhotoURL(URL(string: "https://stockmedia.nathanfennel.com/media/sample.jpg")!))
        for url in ["https://stockmedia.nathanfennel.com/v1/catalog.json", "http://stockmedia.nathanfennel.com/media/sample.jpg",
                    "https://stockmedia.nathanfennel.com.evil.invalid/media/sample.jpg", "https://other.invalid/media/a.jpg"] {
            XCTAssertFalse(TVStockPhoto.publishedPhotoURL(URL(string: url)!))
        }
    }
    #endif
}
