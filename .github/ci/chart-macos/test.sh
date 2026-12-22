#!/usr/bin/env bash
set -euo pipefail
unset LOOM_PORTABLE LOOM_HEADLESS
log=$(mktemp "$RUNNER_TEMP/loom-xctest.XXXXXX")
trap 'rm -f -- "$log"' EXIT
if ! xcrun swift test --jobs 2 --scratch-path "$RUNNER_TEMP/loom-chart-build" --disable-swift-testing      -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types      --filter '(^|[./])ChartRenderPresentationTests([./]|$)|ChartRendererTests.*(testSkeletonErrorAndCurrencyStatesRenderAndSizeCorrectly|testSkeletonLegendStaysInsideTheCard)' >"$log" 2>&1; then
    tail -n 25 "$log" | cut -c 1-280
    exit 1
fi
awk -F "'" '
  BEGIN {
    expected["ChartRenderPresentationTests/testUsesTheStandardizedCGRectAccessorsForInvertedBounds"] = 1
    expected["ChartRenderPresentationTests/testBoundsMatchTheNativeCutoffAndNonFiniteComparison"] = 1
    expected["ChartRenderPresentationTests/testUndrawableWidthSkipsHeightAndDrawableWidthReadsItOnce"] = 1
    expected["ChartRenderPresentationTests/testErrorDoesNotRunTheLoadingCallback"] = 1
    expected["ChartRenderPresentationTests/testWithoutErrorTheLoadingCallbackRunsExactlyOnce"] = 1
    expected["ChartRenderPresentationTests/testResolvesEachFrameWithoutRetainingStaleState"] = 1
    expected["ChartRendererTests/testSkeletonErrorAndCurrencyStatesRenderAndSizeCorrectly"] = 1
    expected["ChartRendererTests/testSkeletonLegendStaysInsideTheCard"] = 1
  }
  /^Test Case / && / (failed|skipped) \(/ { failed = 1 }
  /^Test Case / && / passed \(/ {
    name = $2
    sub(/^-\[/, "", name)
    sub(/\]$/, "", name)
    gsub(/[ .]/, "/", name)
    n = split(name, parts, "/")
    if (n < 2) { failed = 1; next }
    id = parts[n - 1] "/" parts[n]
    if (!(id in expected) || ++seen[id] != 1) failed = 1
  }
  END {
    for (id in expected) if (seen[id] != 1) failed = 1
    exit failed + 0
  }
' "$log" || { tail -n 20 "$log" | cut -c 1-280; exit 1; }
