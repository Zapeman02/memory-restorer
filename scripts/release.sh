#!/bin/zsh
# Usage: ./scripts/release.sh
# Asks for the new version, merges the version bump into main through a PR (main is protected),
# then builds, signs and publishes the GitHub release from the updated main.
# AltStore reads apps.json from the latest release, so users get the update when the release is published.
# Needs: the signing key in the Keychain (swift scripts/sign.swift keygen), its public key in signing-key.pub and the GitHub CLI logged in (gh auth login).
set -e
cd "$(dirname "$0")/.."

alert() {
    osascript -e 'on run argv' -e 'display alert (item 1 of argv) message (item 2 of argv)' -e 'end run' "$1" "$2" >/dev/null
}

fail() {
    echo "$1" >&2
    osascript -e 'on run argv' -e 'display alert "Release failed" message (item 1 of argv) as critical' -e 'end run' "$1" >/dev/null
    exit 1
}

trap 'fail "A step failed (line $LINENO). See the Terminal output."' ERR

[[ -z "$(git status --porcelain)" ]] || fail "Commit or stash your changes first."
if ! swift scripts/sign.swift public >/dev/null 2>&1; then
    expected=$(cat signing-key.pub)
    key=$(osascript -e 'text returned of (display dialog "No signing key on this Mac yet. Paste the private key from your password manager:" default answer "" with hidden answer buttons {"Cancel", "Save"} default button "Save" with title "Release Memory Restorer")' 2>/dev/null) \
        || { echo "Cancelled."; exit 0; }
    print -rn -- "$key" | swift scripts/sign.swift import "$expected" || fail "That key doesn't match signing-key.pub. Nothing was saved."
    unset key
fi
[[ "$(swift scripts/sign.swift public)" == "$(cat signing-key.pub)" ]] || fail "The key in the Keychain doesn't match signing-key.pub."
gh auth status >/dev/null 2>&1 || fail "The GitHub CLI isn't logged in. Run: gh auth login"

git checkout -q main
git pull -q --ff-only

project=MemoryRestorer.xcodeproj/project.pbxproj
setting() { sed -n "s/.*$1 = \(.*\);/\1/p" "$project" | head -1; }
current=$(setting MARKETING_VERSION)
build=$(($(setting CURRENT_PROJECT_VERSION) + 1))
parts=(${(s:.:)current})
parts[-1]=$((parts[-1] + 1))
suggested=${(j:.:)parts}

version=$(osascript -e 'on run argv' \
    -e 'text returned of (display dialog "New version (current is " & item 1 of argv & "):" default answer (item 2 of argv) buttons {"Cancel", "Release"} default button "Release" with title "Release Memory Restorer")' \
    -e 'end run' "$current" "$suggested" 2>/dev/null) || { echo "Cancelled."; exit 0; }

[[ "$version" =~ '^[0-9]+(\.[0-9]+)*$' ]] || fail "\"$version\" is not a version number like $suggested."
[[ "$version" != "$current" && "$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -1)" == "$version" ]] \
    || fail "$version is not newer than $current."
[[ -z "$(git ls-remote --tags origin "v$version")" ]] || fail "The tag v$version already exists on GitHub."

branch="release/v$version"
echo "Bumping version to $version on $branch"
git checkout -q -b "$branch"
sed -i '' -e "s|MARKETING_VERSION = .*;|MARKETING_VERSION = $version;|" \
          -e "s|CURRENT_PROJECT_VERSION = .*;|CURRENT_PROJECT_VERSION = $build;|" "$project"
git commit -q -am "Bump version to $version"
git push -q -u origin "$branch"
gh pr create --base main --head "$branch" --title "Release v$version" --body "Bump version to $version." >/dev/null

echo "Waiting for CI"
for _ in {1..24}; do
    [[ "$(gh pr view "$branch" --json statusCheckRollup --jq '.statusCheckRollup | length')" -gt 0 ]] && break
    sleep 5
done
gh pr checks "$branch" --watch --interval 15 >/dev/null || fail "CI failed for $branch. Nothing was released."
gh pr merge "$branch" --merge --delete-branch >/dev/null

git checkout -q main
git pull -q --ff-only

echo "Building and signing v$version"
./scripts/build.sh release
git tag "v$version"
git push -q origin "v$version"
gh release create "v$version" build/MemoryRestorer.ipa build/MemoryRestorer.ipa.sig build/MemoryRestorer.sbom.cdx.json build/apps.json \
    --title "Memory Restorer $version" --generate-notes >/dev/null

echo "Released v$version"
alert "Memory Restorer v$version is released" "https://github.com/Zapeman02/memory-restorer/releases/tag/v$version"
