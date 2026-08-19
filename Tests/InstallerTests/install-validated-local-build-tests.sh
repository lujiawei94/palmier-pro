#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
installer="$repo_root/scripts/install-validated-local-build.sh"
helper="$repo_root/scripts/replace-app-atomically.swift"
test_root="$(mktemp -d /private/tmp/palmier-installer-tests.XXXXXX)"
trap 'rm -rf "$test_root"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_failure() {
    local expected="$1"
    shift
    local output
    if output="$("$@" 2>&1)"; then fail "command unexpectedly succeeded: $*"; fi
    [[ "$output" == *"$expected"* ]] || fail "missing error '$expected' in: $output"
}

make_app() {
    local path="$1" identity="$2" build="$3"
    mkdir -p "$path/Contents/MacOS"
    printf '#!/bin/sh\nexit 0\n' > "$path/Contents/MacOS/PalmierPro"
    chmod +x "$path/Contents/MacOS/PalmierPro"
    /usr/libexec/PlistBuddy -c 'Add :CFBundleIdentifier string io.palmier.pro' "$path/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Add :CFBundleExecutable string PalmierPro' "$path/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Add :CFBundleShortVersionString string 0.7.6-wood.1' "$path/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $build" "$path/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :PalmierForkBuildIdentity string $identity" "$path/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Add :PalmierRequiresManagedUpdates bool true' "$path/Contents/Info.plist"
    /usr/bin/codesign --force --deep --sign - "$path" >/dev/null
}

make_manifest() {
    local app="$1" output="$2" rollback_hash="$3"
    local executable_hash cdhash
    executable_hash="$(/usr/bin/shasum -a 256 "$app/Contents/MacOS/PalmierPro" | /usr/bin/awk '{print $1}')"
    cdhash="$(/usr/bin/codesign -dvvv "$app" 2>&1 | /usr/bin/awk -F= '/^CDHash=/{print $2}')"
    printf '{"schema_version":1,"palmier_source_sha":"%040d","bundle_short_version":"0.7.6-wood.1","bundle_build_version":"8401","executable_sha256":"%s","cdhash":"%s","skill_sha":"%040d","capability_fingerprint":"%064d","verified_at":"2026-08-19T20:00:00+08:00","rollback_bundle_sha256":"%s"}\n' 0 "$executable_hash" "$cdhash" 0 0 "$rollback_hash" > "$output"
}

bundle_hash() {
    local app="$1"
    {
        find -P "$app" -type f -print | LC_ALL=C sort | while IFS= read -r file; do
            printf '%s\0' "${file#"$app"/}"
            /usr/bin/shasum -a 256 "$file" | /usr/bin/awk '{print $1}'
        done
    } | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
}

candidate="$test_root/Candidate.app"
current="$test_root/Current.app"
rollback="$test_root/Rollback.app"
make_app "$candidate" wood-video 8401
make_app "$current" wood-video 8400
make_app "$rollback" wood-video 8400
rollback_hash="$(bundle_hash "$rollback")"
manifest="$test_root/release.json"
make_manifest "$candidate" "$manifest" "$rollback_hash"

"$installer" --verify-only --manifest "$manifest" "$candidate" >/dev/null

fake_helper="$test_root/fake-helper"
helper_log="$test_root/helper.log"
printf '#!/bin/sh\nprintf called > "%s"\n' "$helper_log" > "$fake_helper"
chmod +x "$fake_helper"

expect_failure 'install mode requires --rollback' \
    "$installer" --manifest "$manifest" --current "$current" --replace-helper "$fake_helper" "$candidate"
test ! -e "$helper_log" || fail 'replacement helper ran before rollback validation'

expect_failure 'rollback hash' \
    "$installer" --manifest "$manifest" --current "$current" --rollback "$rollback" \
    --rollback-sha256 "$(printf 'f%.0s' {1..64})" --replace-helper "$fake_helper" "$candidate"
test ! -e "$helper_log" || fail 'replacement helper ran after wrong rollback hash'

bad="$test_root/BadIdentity.app"
make_app "$bad" wrong-fork 8401
bad_manifest="$test_root/bad-release.json"
make_manifest "$bad" "$bad_manifest" "$rollback_hash"
expect_failure 'candidate fork identity mismatch' \
    "$installer" --verify-only --manifest "$bad_manifest" "$bad"

ln -s "$candidate" "$test_root/Symlink.app"
expect_failure 'candidate must not be a symbolic link' \
    "$installer" --verify-only --manifest "$manifest" "$test_root/Symlink.app"

expect_failure 'candidate and current application must be distinct' \
    "$installer" --manifest "$manifest" --current "$candidate" --rollback "$rollback" \
    --rollback-sha256 "$rollback_hash" --replace-helper "$fake_helper" "$candidate"

old="$test_root/old"
new="$test_root/new"
mkdir "$old" "$new"
printf old > "$old/value"
printf new > "$new/value"
/usr/bin/swift "$helper" "$old" "$new" palmier-test-backup >/dev/null
test "$(cat "$old/value")" = new || fail 'atomic helper did not install replacement'
test "$(cat "$test_root/palmier-test-backup/value")" = old || fail 'atomic helper did not preserve backup'

echo 'Installer tests passed.'
