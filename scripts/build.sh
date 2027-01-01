#!/bin/zsh
# Usage: ./scripts/build.sh           -> build/MemoryRestorer.ipa, .sbom.cdx.json and apps.json
#        ./scripts/build.sh release   -> the same from an up to date main only, and signs the .ipa (.ipa.sig)
# The app itself is unsigned, since AltStore signs it with each user's own Apple ID.
set -e
cd "$(dirname "$0")/.."

if [[ "$1" == "release" ]]; then
    git fetch -q origin main
    if [[ "$(git branch --show-current)" != "main" || -n "$(git status --porcelain)" \
          || "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]]; then
        echo "Releases are built from main only: check out main, commit everything and pull first." >&2
        exit 1
    fi
fi

rm -rf build
xcodebuild -quiet -project MemoryRestorer.xcodeproj -scheme MemoryRestorer -configuration Release -derivedDataPath build/derived \
    -destination "generic/platform=iOS" -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
app=build/derived/Build/Products/Release-iphoneos/MemoryRestorer.app
ipa=build/MemoryRestorer.ipa
mkdir -p build/package/Payload
cp -R "$app" build/package/Payload/
(cd build/package && zip -qry ../MemoryRestorer.ipa Payload)
python3 scripts/sbom.py "$app" build/MemoryRestorer.sbom.cdx.json
python3 scripts/source.py "$app" "$ipa" build/apps.json
rm -rf build/package build/derived

if [[ "$1" == "release" ]]; then swift scripts/sign.swift sign "$ipa" > "$ipa.sig"; fi
echo "Built $ipa"
