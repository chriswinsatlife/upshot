#!/usr/bin/env bash
set -euo pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_directory="$(cd "$script_directory/.." && pwd)"
session_directory="$repository_directory/.local/macos_hot_reload"
library_package="$repository_directory/tools/MacOSHotReload"
library_build="$session_directory/library_build"
application_build="$session_directory/application_build"
library_binary="$library_build/Build/Products/Debug/PackageFrameworks/MacOSHotReload.framework/MacOSHotReload"
event_log="$session_directory/events.jsonl"
console_log="$session_directory/application_console.log"
source_directory="$repository_directory/Upshot"
application_bundle="$application_build/Build/Products/Debug Dev/Upshot Dev.app"
process_name="Upshot Dev"

usage() {
    echo 'usage: macos_hot_reload.sh build | launch | stop' >&2
    echo '       macos_hot_reload.sh wait --written-after <epoch seconds> --file <Swift path> [--timeout <seconds>]' >&2
}

build() {
    mkdir -p "$session_directory"
    local result_bundle
    result_bundle="$session_directory/build_$(date +%Y%m%d_%H%M%S)_$$.xcresult"
    (
        cd "$library_package"
        xcodebuild -scheme MacOSHotReload -configuration Debug -destination 'platform=macOS' \
            -derivedDataPath "$library_build" CODE_SIGNING_ALLOWED=NO build
    ) > "$session_directory/library_build.log" 2>&1 || {
        tail -60 "$session_directory/library_build.log" >&2
        return 1
    }
    test -f "$library_binary"
    xcodebuild -project "$repository_directory/Upshot.xcodeproj" -scheme "Upshot Dev" \
        -configuration "Debug Dev" -destination 'platform=macOS' -derivedDataPath "$application_build" \
        -resultBundlePath "$result_bundle" \
        "OTHER_LDFLAGS=\$(inherited) -Xlinker -interposable" \
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS=\$(inherited) DEBUG HOT_RELOAD" \
        EMIT_FRONTEND_COMMAND_LINES=YES COMPILATION_CACHE_ENABLE_CACHING=NO \
        SWIFT_COMPILATION_MODE=singlefile ENABLE_DEBUG_DYLIB=NO ENABLE_HARDENED_RUNTIME=NO \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
        build \
        > "$session_directory/application_build.log" 2>&1 || {
        tail -60 "$session_directory/application_build.log" >&2
        return 1
    }
    codesign --force --deep --sign - "$application_bundle"
    echo "Build output: $application_bundle"
}

launch() {
    test -f "$library_binary" || { echo 'Run build before launch.' >&2; return 1; }
    local build_log
    build_log="$(bun -e '
        const fs = require("node:fs")
        const path = require("node:path")
        const directory = process.argv[1]
        const logs = fs.readdirSync(directory).filter(name => name.endsWith(".xcactivitylog"))
            .map(name => path.join(directory, name))
            .sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs)
        if (!logs[0]) process.exit(1)
        console.log(logs[0])
    ' "$application_build/Logs/Build")"
    test -f "$build_log"
    stop
    if /usr/bin/pgrep -x "$process_name" > /dev/null; then
        echo 'Upshot Dev is already running outside this session. Close that development process before launch.' >&2
        return 1
    fi
    : > "$event_log"
    : > "$console_log"
    /usr/bin/open -g -n "$application_bundle" --stdout "$console_log" --stderr "$console_log" \
        --env "DYLD_INSERT_LIBRARIES=$library_binary" \
        --env "INJECTION_DIRECTORIES=$source_directory" \
        --env "MACOS_HOT_RELOAD_EVENT_LOG=$event_log" \
        --args -HotReloadingBuildLogsDir "$build_log"
    local waited=0
    until rg -q 'Watching for source changes' "$console_log"; do
        sleep 1
        waited=$((waited + 1))
        if [ "$waited" -ge 90 ]; then
            tail -30 "$console_log" >&2
            return 1
        fi
    done
    local warmup_file="$source_directory/macos_hot_reload_warmup_$$.txt"
    date +%s > "$warmup_file"
    sleep 2
    rm -f "$warmup_file"
    /usr/bin/pgrep -x "$process_name" > "$session_directory/process.pid"
    printf '%s\n' "$build_log" > "$session_directory/build_log_path.txt"
    echo "Watching $source_directory; events: $event_log"
}

stop() {
    if [ -f "$session_directory/process.pid" ]; then
        local process_identifier
        process_identifier="$(cat "$session_directory/process.pid")"
        if [ "$(ps -p "$process_identifier" -o comm=)" = "$application_bundle/Contents/MacOS/$process_name" ]; then
            kill "$process_identifier"
        fi
        rm -f "$session_directory/process.pid"
    fi
}

subcommand="${1:---help}"
shift || true
case "$subcommand" in
    build) [ "$#" -eq 0 ] || { usage; exit 2; }; build ;;
    launch) [ "$#" -eq 0 ] || { usage; exit 2; }; launch ;;
    stop) [ "$#" -eq 0 ] || { usage; exit 2; }; stop ;;
    wait) exec bun "$script_directory/wait_for_macos_hot_reload.ts" --event-log "$event_log" --console-log "$console_log" "$@" ;;
    --help|-h) usage ;;
    *) usage; exit 2 ;;
esac
