import Foundation
@_spi(LoomChartRenderer) import LoomCore
import XCTest

final class ChartRenderPresentationTests: XCTestCase {
    func testUsesTheStandardizedCGRectAccessorsForInvertedBounds() {
        let inverted = CGRect(x: 40, y: 30, width: -10, height: -8)
        XCTAssertLessThan(inverted.size.width, 0)
        XCTAssertLessThan(inverted.size.height, 0)
        XCTAssertEqual(inverted.width, 10)
        XCTAssertEqual(inverted.height, 8)
        XCTAssertTrue(ChartRenderPresentation.hasDrawableBounds(width: inverted.width, height: inverted.height))
    }

    func testBoundsMatchTheNativeCutoffAndNonFiniteComparison() {
        for rect in [CGRect.zero, CGRect(x: 0, y: 0, width: 1, height: 200), CGRect(x: 0, y: 0, width: 320, height: 1)] {
            XCTAssertFalse(ChartRenderPresentation.hasDrawableBounds(width: rect.width, height: rect.height))
        }
        let nonFinite = CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100)
        XCTAssertFalse(ChartRenderPresentation.hasDrawableBounds(width: nonFinite.width, height: nonFinite.height))
        XCTAssertTrue(ChartRenderPresentation.hasDrawableBounds(width: 1.01, height: 1.01))
    }

    func testUndrawableWidthSkipsHeightAndDrawableWidthReadsItOnce() {
        var accesses: [String] = []
        func width(_ value: CGFloat) -> CGFloat { accesses.append("width"); return value }
        func height() -> CGFloat { accesses.append("height"); return 10 }
        XCTAssertFalse(ChartRenderPresentation.hasDrawableBounds(width: width(1), height: height()))
        XCTAssertEqual(accesses, ["width"])
        accesses.removeAll()
        XCTAssertTrue(ChartRenderPresentation.hasDrawableBounds(width: width(2), height: height()))
        XCTAssertEqual(accesses, ["width", "height"])
    }

    func testErrorDoesNotRunTheLoadingCallback() {
        var loadingReads = 0
        XCTAssertEqual(ChartRenderPresentation.resolve(hasError: true) {
            loadingReads += 1
            return true
        }, .error)
        XCTAssertEqual(loadingReads, 0)
    }

    func testWithoutErrorTheLoadingCallbackRunsExactlyOnce() {
        var loadingReads = 0
        for isLoading in [true, false] {
            XCTAssertEqual(ChartRenderPresentation.resolve(hasError: false) {
                loadingReads += 1
                return isLoading
            }, isLoading ? .loading : .chart)
        }
        XCTAssertEqual(loadingReads, 2)
    }

    func testResolvesEachFrameWithoutRetainingStaleState() {
        let options: [(hasError: Bool, isLoading: Bool)] = [(false, true), (true, true), (false, true), (false, false)]
        let expected: [ChartRenderPresentation] = [.loading, .error, .loading, .chart]
        let actual = options.map { option in
            ChartRenderPresentation.resolve(hasError: option.hasError) { option.isLoading }
        }
        XCTAssertEqual(actual, expected)
    }
}
