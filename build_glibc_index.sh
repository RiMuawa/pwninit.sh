#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${HOME}/glibc-all-in-one/libs"
OUTPUT_FILE="${HOME}/.cache/glibc_index.tsv"

mkdir -p "$(dirname "$OUTPUT_FILE")"
: > "$OUTPUT_FILE"

find_build_id() {
    local f="$1"
    file "$f" 2>/dev/null | sed -n 's/.*BuildID\[sha1\]=\([0-9a-fA-F]\+\).*/\1/p'
}

find_arch() {
    local f="$1"
    local out
    out="$(file "$f" 2>/dev/null || true)"
    if printf '%s' "$out" | grep -q 'x86-64'; then
        printf 'amd64\n'
    elif printf '%s' "$out" | grep -q '80386'; then
        printf 'i386\n'
    else
        printf 'unknown\n'
    fi
}

find_ld() {
    local dir="$1"

    for cand in \
        "$dir/ld-linux-x86-64.so.2" \
        "$dir/ld-linux.so.2" \
        "$dir/ld-linux-aarch64.so.1"
    do
        if [ -f "$cand" ]; then
            printf '%s\n' "$cand"
            return 0
        fi
    done

    local fallback
    fallback="$(find "$dir" -maxdepth 1 -type f -name 'ld-*.so' | sort | head -n1 || true)"
    if [ -n "$fallback" ]; then
        printf '%s\n' "$fallback"
        return 0
    fi

    return 1
}

for dir in "$BASE_DIR"/*; do
    [ -d "$dir" ] || continue

    dirname="$(basename "$dir")"
    libc_link="$dir/libc.so.6"

    [ -e "$libc_link" ] || continue

    real_libc="$(readlink -f "$libc_link")"
    [ -f "$real_libc" ] || continue

    build_id="$(find_build_id "$real_libc")"
    arch="$(find_arch "$real_libc")"
    ld_path="$(find_ld "$dir" || true)"

    pkg="${dirname%_*}"

    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$dirname" \
        "$pkg" \
        "${arch:-unknown}" \
        "${build_id:-}" \
        "$real_libc" \
        "${ld_path:-}" \
        >> "$OUTPUT_FILE"
done

echo "index written to: $OUTPUT_FILE"
echo "format: dir_name<TAB>pkg<TAB>arch<TAB>build_id<TAB>libc_path<TAB>ld_path"