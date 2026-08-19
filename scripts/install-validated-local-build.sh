#!/bin/bash
set -euo pipefail

usage() {
    echo "usage: $0 [--verify-only] --manifest RELEASE.json [--current CURRENT.app] [--rollback ROLLBACK.app --rollback-sha256 HASH] [--replace-helper PATH] CANDIDATE.app" >&2
    exit 2
}

mode=install
manifest=
current=/Applications/PalmierPro.app
rollback=
rollback_sha256=
replace_helper=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --verify-only) mode=verify; shift ;;
        --manifest) [ "$#" -ge 2 ] || usage; manifest="$2"; shift 2 ;;
        --current) [ "$#" -ge 2 ] || usage; current="$2"; shift 2 ;;
        --rollback) [ "$#" -ge 2 ] || usage; rollback="$2"; shift 2 ;;
        --rollback-sha256) [ "$#" -ge 2 ] || usage; rollback_sha256="$2"; shift 2 ;;
        --replace-helper) [ "$#" -ge 2 ] || usage; replace_helper="$2"; shift 2 ;;
        --*) usage ;;
        *) break ;;
    esac
done
[ "$#" -eq 1 ] || usage
candidate="$1"
repo_root="$(cd "$(dirname "$0")/.." && pwd -P)"
[ -n "$replace_helper" ] || replace_helper="$repo_root/scripts/replace-app-atomically.swift"

absolute_app() {
    local label="$1" path="$2"
    case "$path" in /*.app) ;; *) echo "error: $label must be an absolute .app path" >&2; return 1 ;; esac
    [ -d "$path" ] || { echo "error: $label does not exist: $path" >&2; return 1; }
    [ ! -L "$path" ] || { echo "error: $label must not be a symbolic link" >&2; return 1; }
}

plist_value() {
    /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"
}

manifest_value() {
    /usr/bin/plutil -extract "$1" raw -o - "$manifest"
}

sha256_file() {
    /usr/bin/shasum -a 256 "$1" | /usr/bin/awk '{print $1}'
}

bundle_sha256() {
    local app="$1"
    {
        find -P "$app" -type f -print | LC_ALL=C sort | while IFS= read -r file; do
            printf '%s\0' "${file#"$app"/}"
            sha256_file "$file"
        done
    } | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
}

require_hash() {
    local label="$1" value="$2" length="$3"
    [[ "$value" =~ ^[0-9a-f]{$length}$ ]] || {
        echo "error: $label must be $length lowercase hexadecimal characters" >&2
        return 1
    }
}

verify_candidate() {
    local app="$1"
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null
    [ "$(plist_value "$app" CFBundleIdentifier)" = io.palmier.pro ] || {
        echo "error: candidate bundle identifier mismatch" >&2; return 1;
    }
    [ "$(plist_value "$app" PalmierForkBuildIdentity)" = wood-video ] || {
        echo "error: candidate fork identity mismatch" >&2; return 1;
    }
    [ "$(plist_value "$app" PalmierRequiresManagedUpdates)" = true ] || {
        echo "error: candidate must require managed updates" >&2; return 1;
    }
    local version build executable expected_hash actual_hash expected_cdhash actual_cdhash
    version="$(plist_value "$app" CFBundleShortVersionString)"
    build="$(plist_value "$app" CFBundleVersion)"
    executable="$(plist_value "$app" CFBundleExecutable)"
    [[ "$build" =~ ^[0-9]+$ ]] || { echo "error: candidate build is not numeric" >&2; return 1; }
    [ "$version" = "$(manifest_value bundle_short_version)" ] || {
        echo "error: candidate short version does not match manifest" >&2; return 1;
    }
    [ "$build" = "$(manifest_value bundle_build_version)" ] || {
        echo "error: candidate build does not match manifest" >&2; return 1;
    }
    expected_hash="$(manifest_value executable_sha256)"
    require_hash executable_sha256 "$expected_hash" 64
    actual_hash="$(sha256_file "$app/Contents/MacOS/$executable")"
    [ "$actual_hash" = "$expected_hash" ] || { echo "error: candidate executable hash mismatch" >&2; return 1; }
    expected_cdhash="$(manifest_value cdhash)"
    require_hash cdhash "$expected_cdhash" 40
    actual_cdhash="$(/usr/bin/codesign -dvvv "$app" 2>&1 | /usr/bin/awk -F= '/^CDHash=/{print $2}')"
    [ "$actual_cdhash" = "$expected_cdhash" ] || { echo "error: candidate cdhash mismatch" >&2; return 1; }
}

case "$manifest" in /*.json) ;; *) echo "error: --manifest must be an absolute JSON path" >&2; exit 2 ;; esac
[ -f "$manifest" ] && [ ! -L "$manifest" ] || { echo "error: manifest is missing or symbolic" >&2; exit 2; }
[ "$(manifest_value schema_version)" = 1 ] || { echo "error: unsupported manifest schema" >&2; exit 1; }
absolute_app candidate "$candidate"
verify_candidate "$candidate"

if [ "$mode" = verify ]; then
    echo "validated: $candidate"
    exit 0
fi

[ -n "$rollback" ] && [ -n "$rollback_sha256" ] || {
    echo "error: install mode requires --rollback and --rollback-sha256" >&2
    exit 2
}
absolute_app current "$current"
absolute_app rollback "$rollback"
[ ! "$candidate" -ef "$current" ] || {
    echo "error: candidate and current application must be distinct" >&2
    exit 2
}
[ ! "$candidate" -ef "$rollback" ] && [ ! "$current" -ef "$rollback" ] || {
    echo "error: candidate, current, and rollback applications must be distinct" >&2
    exit 2
}
require_hash rollback_sha256 "$rollback_sha256" 64
manifest_rollback_sha256="$(manifest_value rollback_bundle_sha256)"
require_hash rollback_bundle_sha256 "$manifest_rollback_sha256" 64
[ "$rollback_sha256" = "$manifest_rollback_sha256" ] || {
    echo "error: rollback hash does not match manifest" >&2
    exit 1
}
[ "$(bundle_sha256 "$rollback")" = "$rollback_sha256" ] || {
    echo "error: rollback hash mismatch" >&2
    exit 1
}

current_build="$(plist_value "$current" CFBundleVersion)"
candidate_build="$(plist_value "$candidate" CFBundleVersion)"
[[ "$current_build" =~ ^[0-9]+$ ]] || { echo "error: current build is not numeric" >&2; exit 1; }
[ "$candidate_build" -ge "$current_build" ] || { echo "error: candidate build is older than current" >&2; exit 1; }

current_parent="$(dirname "$current")"
stage_root="$(mktemp -d "$current_parent/.PalmierPro.install.XXXXXX")"
stage="$stage_root/PalmierPro.app"
cleanup() { [ ! -e "$stage_root" ] || /bin/rm -rf "$stage_root"; }
trap cleanup EXIT
/usr/bin/ditto "$candidate" "$stage"
verify_candidate "$stage"
backup_name="PalmierPro.backup-$(/bin/date '+%Y%m%d-%H%M%S').app"
"$replace_helper" "$current" "$stage" "$backup_name"
trap - EXIT
[ ! -e "$stage_root" ] || /bin/rm -rf "$stage_root"
echo "installed: $current"
echo "backup: $current_parent/$backup_name"
