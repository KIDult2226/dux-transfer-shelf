#!/usr/bin/env bash
# Type-checks the plugin QML with the same import paths DMS itself uses.
# Usage: tests/lint-qml.sh [path-to-shell-quickshell-dir]
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
shell_dir="${1:-$HOME/.config/aur-local/dux-shell-local/dux-work/quickshell}"
ini="${shell_dir}/.qmlls.ini"
lint="${QMLLINT:-/usr/lib/qt6/bin/qmllint}"

args=(--ignore-settings --bare -W 0)
if [[ -f "$ini" ]]; then
    build_dir="$(sed -n 's/^buildDir="\(.*\)"$/\1/p' "$ini" | head -n1)"
    import_paths="$(sed -n 's/^importPaths="\(.*\)"$/\1/p' "$ini" | head -n1)"
    if [[ -n "$build_dir" && -d "$build_dir" ]]; then
        args+=(-I "$build_dir")
    else
        echo "warning: Quickshell tooling VFS not found at $build_dir; using installed QML imports" >&2
    fi
    if [[ -n "$import_paths" ]]; then
        IFS=':' read -r -a paths <<< "$import_paths"
        for path in "${paths[@]}"; do
            [[ -n "$path" ]] && args+=(-I "$path")
        done
    fi
fi
args+=(-I "$here")

status=0
for file in "$here"/*.qml; do
    output="$("$lint" "${args[@]}" "$file" 2>&1 || true)"
    # Unqualified delegate access and Wayland type availability are baseline
    # noise in plugin trees (the in-tree prototype shows the same warnings).
    filtered="$(printf '%s\n' "$output" | grep -E '^Error|missing-property|Syntax error|is not a type' || true)"
    if [[ -n "$filtered" ]]; then
        printf '%s: %s\n' "$file" "$filtered" >&2
        status=1
    fi
done
exit $status
