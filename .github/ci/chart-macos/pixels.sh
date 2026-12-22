#!/usr/bin/env bash
set -euo pipefail
[[ $(uname -s) == Darwin ]]
[[ $1 == $(git rev-parse HEAD^1) && $2 == $(git rev-parse HEAD) ]]
unset LOOM_PORTABLE LOOM_HEADLESS LOOM_SHOT_TREE
export TZ=UTC LC_ALL=C LANG=C
pack=$(cd -- "$(dirname -- "$0")" && pwd -P)
tmp=$(mktemp -d "$RUNNER_TEMP/loom-chart-pixels.XXXXXX")
baseline_source="$tmp/parent"
cleanup() {
    local status=$? cleanup_status=0
    if [[ -f "$baseline_source/.git" ]]; then
        git worktree remove --force -- "$baseline_source" || cleanup_status=$?
    fi
    rm -rf -- "$tmp" || cleanup_status=$?
    if (( status == 0 )); then status=$cleanup_status; fi
    exit "$status"
}
trap cleanup EXIT
lim() { python3 "$pack/bounded-run.py" "$@"; }
build=(xcrun swift build --configuration debug --product loomc --jobs 2 -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types)
bin="$RUNNER_TEMP/loom-chart-build/debug/loomc"
fixture="$pack/chart-presentation.loom"
lim 260 loomc-candidate-build "${build[@]}" --scratch-path "$RUNNER_TEMP/loom-chart-build"
[[ -x $bin ]]
lim 34 apple-pixel-decoder xcrun swiftc "$pack/pixel-gate.swift" -o "$tmp/compare-pixels"
lim 75 candidate-native-shot "$bin" shot "$fixture" --all "$tmp/candidate"
lim 22 candidate-pixels "$tmp/compare-pixels" "$tmp/candidate"
echo 'Candidate smoke: 12 native PNGs decoded and expected state checks passed.'
git worktree add --quiet --detach "$baseline_source" "$1"
test "$(git -C "$baseline_source" rev-parse HEAD)" = "$1"
lim 260 loomc-baseline-build "${build[@]}" --package-path "$baseline_source" --scratch-path "$tmp/baseline-build"
baseline_bin="$tmp/baseline-build/debug/loomc"
[[ -x $baseline_bin ]]
lim 75 baseline-native-shot "$baseline_bin" shot "$fixture" --all "$tmp/baseline"
lim 25 paired-pixels "$tmp/compare-pixels" "$tmp/candidate" "$tmp/baseline"
echo 'Native static A/B: decoded pixels match in 12 of 12 scenarios and themes on one macOS host. No performance claim.'
