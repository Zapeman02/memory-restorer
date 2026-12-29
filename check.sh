#!/bin/bash
# Runs every check: matching, rendering, app flow and saving to Photos.
# "./check.sh unit" skips the slow simulator tests.
set -euo pipefail
cd "$(dirname "$0")"

out=testdata/out
[ -d $out/small ] || python3 testdata/generate.py $out/small
[ -d $out/shifted ] || python3 testdata/generate.py $out/shifted --clock-offset -5 --parts 3 --zip64
[ -d $out/large ] || python3 testdata/generate.py $out/large --bulk 2000 --parts 4
[ -d $out/split ] || python3 testdata/generate.py $out/split --split
[ -d $out/copies ] || python3 testdata/generate.py $out/copies --copies --parts 1
for export in small shifted large; do python3 testdata/verify.py $out/$export; done

swift test --quiet --package-path SnapCore
[ "${1:-}" = unit ] && { echo "Unit checks passed"; exit; }

app_tests() {
    xcodebuild -quiet -project SnapRebuild.xcodeproj -scheme SnapRebuild -derivedDataPath DerivedData \
        -destination "platform=iOS Simulator,name=${SIMULATOR:-iPhone 17 Pro}" -parallel-testing-enabled NO \
        test -only-testing:"$1"
}
# New names every time, since the simulator's Photos remembers what earlier runs saved.
rm -rf $out/fresh && python3 testdata/generate.py $out/fresh --seed $RANDOM

python3 testdata/server.py $out/small & server=$!
trap 'kill $server' EXIT

# The UI tests come first, since they grant the photo access that the other tests need.
app_tests SnapRebuildUITests
app_tests SnapRebuildTests
echo "All checks passed"
