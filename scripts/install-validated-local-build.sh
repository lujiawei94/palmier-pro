#!/bin/bash
set -euo pipefail

usage() {
    echo "usage: $0 [--check] /absolute/path/PalmierPro.app" >&2
    exit 2
}

mode="install"
if [ "${1:-}" = "--check" ]; then
    mode="check"
    shift
fi
[ "$#" -eq 1 ] || usage

candidate="$1"
case "$candidate" in
    /*.app) ;;
    *) echo "error: candidate must be an absolute .app path" >&2; exit 2 ;;
esac
[ -d "$candidate" ] || { echo "error: candidate does not exist: $candidate" >&2; exit 2; }
[ ! -L "$candidate" ] || { echo "error: candidate must not be a symbolic link" >&2; exit 2; }

root="$(cd "$(dirname "$0")/.." && pwd -P)"
plist="$candidate/Contents/Info.plist"
[ -f "$plist" ] || { echo "error: candidate Info.plist is missing" >&2; exit 2; }

read_plist() {
    /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"
}

verify_candidate() {
    local app="$1"
    /usr/bin/codesign --verify --deep --strict "$app"
    [ "$(read_plist "$app" CFBundleIdentifier)" = "io.palmier.pro" ] || {
        echo "error: candidate bundle identifier is not io.palmier.pro" >&2
        return 1
    }
    [ "$(read_plist "$app" PalmierBeatAnalysisVersion)" = "v3-cpu-peak-spacing" ] || {
        echo "error: candidate lacks PalmierBeatAnalysisVersion=v3-cpu-peak-spacing" >&2
        return 1
    }
    [ "$(read_plist "$app" PalmierRequiresManagedUpdates)" = "true" ] || {
        echo "error: candidate does not require managed updates" >&2
        return 1
    }
    local build
    build="$(read_plist "$app" CFBundleVersion)"
    case "$build" in
        ''|*[!0-9]*) echo "error: candidate build is not numeric: $build" >&2; return 1 ;;
    esac
}

verify_candidate "$candidate"

current="/Applications/PalmierPro.app"
if [ -d "$current" ]; then
    current_build="$(read_plist "$current" CFBundleVersion)"
    candidate_build="$(read_plist "$candidate" CFBundleVersion)"
    case "$current_build" in
        ''|*[!0-9]*) echo "error: installed build is not numeric: $current_build" >&2; exit 1 ;;
    esac
    [ "$candidate_build" -ge "$current_build" ] || {
        echo "error: candidate build $candidate_build is older than installed build $current_build" >&2
        exit 1
    }
fi

(cd "$root" && swift test --filter BeatDetectorTests)

if [ "$mode" = "check" ]; then
    echo "validated: $candidate"
    exit 0
fi

[ "$candidate" != "$current" ] || {
    echo "error: candidate must not be the installed application" >&2
    exit 2
}
[ -d "$current" ] || {
    echo "error: installed PalmierPro.app is missing; refusing an unbacked installation" >&2
    exit 1
}

timestamp="$(/bin/date '+%Y%m%d-%H%M%S')"
stage="/Applications/PalmierPro.patched-staging-$timestamp.app"
backup="/Applications/PalmierPro.backup-$timestamp.app"
failed="/Applications/PalmierPro.failed-$timestamp.app"
[ ! -e "$stage" ] && [ ! -e "$backup" ] && [ ! -e "$failed" ] || {
    echo "error: timestamped install path already exists" >&2
    exit 1
}

/usr/bin/osascript -e 'tell application id "io.palmier.pro" to quit' 2>/dev/null || true
attempt=0
while /usr/bin/pgrep -x PalmierPro >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 20 ] || {
        echo "error: Palmier Pro did not quit normally; installation cancelled" >&2
        exit 1
    }
    /bin/sleep 1
done

/usr/bin/ditto "$candidate" "$stage"
verify_candidate "$stage"

restore_needed=true
restore_on_failure() {
    status=$?
    if [ "$restore_needed" = true ]; then
        if [ -e "$current" ]; then
            /bin/mv "$current" "$failed"
        fi
        if [ -e "$backup" ]; then
            /bin/mv "$backup" "$current"
        fi
    fi
    if [ -e "$stage" ]; then
        case "$stage" in
            /Applications/PalmierPro.patched-staging-*.app) /bin/rm -rf "$stage" ;;
        esac
    fi
    exit "$status"
}
trap restore_on_failure EXIT

/bin/mv "$current" "$backup"
/bin/mv "$stage" "$current"
verify_candidate "$current"
restore_needed=false
trap - EXIT

/usr/bin/open "$current"
echo "installed: $current"
echo "backup: $backup"
