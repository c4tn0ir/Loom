import Foundation

@_spi(LoomChartRenderer)
public enum ChartRenderPresentation {
    case error
    case loading
    case chart

    @inlinable public static func hasDrawableBounds(width: @autoclosure () -> CGFloat, height: @autoclosure () -> CGFloat) -> Bool {
        width() > 1 && height() > 1
    }

    @inlinable public static func resolve(hasError: Bool, loadingWithoutError: () -> Bool) -> Self {
        if hasError { return .error }
        return loadingWithoutError() ? .loading : .chart
    }
}
