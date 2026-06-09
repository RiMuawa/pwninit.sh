#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${HOME}/glibc-all-in-one/libs"
INDEX_FILE="${HOME}/.cache/glibc_index.tsv"

BIN=""
LIBC=""
LD=""
OUT=""
NO_STUB=0
PRINT_BASH_COMPLETION=0

usage() {
    cat <<'EOF'
Usage:
  ./pwninit.sh --bin ./chall --libc ./libc.so.6 [--ld ./ld.so] [--out ./chall_patched] [--no-stub]
  source <(./pwninit.sh --completion-bash)
  source <(pwninit --completion-bash)

Options:
  --bin      target binary
  --libc     libc path
  --ld       optional ld path; if omitted, auto match from local glibc-all-in-one index
  --out      patched binary output path
  --no-stub  do not generate solve.py
  --completion-bash  print bash completion script
  -h, --help show this help
EOF
}

msg() {
    printf '%s\n' "$*"
}

err() {
    printf '[!] %s\n' "$*" >&2
    exit 1
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || err "missing command: $1"
}

realp() {
    readlink -f "$1"
}

ask_if_empty() {
    local var_name="$1"
    local prompt="$2"
    local value="${!var_name:-}"
    if [ -z "$value" ]; then
        if [ -t 0 ] && [ -t 1 ]; then
            read -e -r -p "$prompt" value
        else
            read -r -p "$prompt" value
        fi
        printf -v "$var_name" '%s' "$value"
    fi
}

detect_arch() {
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

get_build_id() {
    local f="$1"
    file "$f" 2>/dev/null | sed -n 's/.*BuildID\[sha1\]=\([0-9a-fA-F]\+\).*/\1/p'
}

get_pkg_from_parent_if_possible() {
    local f="$1"
    local parent base
    parent="$(dirname "$(realp "$f")")"
    base="$(basename "$parent")"

    if [ "$parent" != "$BASE_DIR" ] && [ -d "$parent" ]; then
        case "$base" in
            *_amd64|*_i386)
                printf '%s\n' "${base%_*}"
                return 0
                ;;
        esac
    fi

    return 1
}

get_glibc_version_num() {
    local f="$1"
    local s

    s="$(strings "$f" 2>/dev/null | grep -m1 -E 'GNU C Library|GNU libc|glibc' || true)"

    if [ -n "$s" ]; then
        printf '%s\n' "$s" | grep -oE '[0-9]+\.[0-9]+' | head -n1
        return 0
    fi

    return 1
}

ensure_index() {
    if [ ! -f "$INDEX_FILE" ] || [ ! -s "$INDEX_FILE" ]; then
        err "index not found: $INDEX_FILE ; please run build_glibc_index.sh first"
    fi
}

match_ld_by_buildid_then_version() {
    local libc_path="$1"
    local arch="$2"

    local libc_real build_id pkg version
    libc_real="$(realp "$libc_path")"
    build_id="$(get_build_id "$libc_real" || true)"

    ensure_index

    if [ -n "$build_id" ]; then
        local line
        line="$(awk -F '\t' -v bid="$build_id" -v arch="$arch" '
            $3 == arch && tolower($4) == tolower(bid) && $6 != "" { print; exit }
        ' "$INDEX_FILE")"

        if [ -n "$line" ]; then
            printf '%s\n' "$line"
            return 0
        fi
    fi

    pkg="$(get_pkg_from_parent_if_possible "$libc_real" || true)"
    if [ -n "$pkg" ]; then
        local line
        line="$(awk -F '\t' -v pkg="$pkg" -v arch="$arch" '
            $2 == pkg && $3 == arch && $6 != "" { print; exit }
        ' "$INDEX_FILE")"

        if [ -n "$line" ]; then
            printf '%s\n' "$line"
            return 0
        fi
    fi

    version="$(get_glibc_version_num "$libc_real" || true)"
    if [ -n "$version" ]; then
        local line
        line="$(awk -F '\t' -v ver="$version" -v arch="$arch" '
            $3 == arch && $2 ~ ("^" ver "[-]") && $6 != "" { print; exit }
        ' "$INDEX_FILE")"

        if [ -n "$line" ]; then
            printf '%s\n' "$line"
            return 0
        fi
    fi

    return 1
}

copy_if_needed() {
    local src="$1"
    local dst="$2"

    local src_real dst_real
    src_real="$(readlink -f "$src")"

    if [ -e "$dst" ]; then
        dst_real="$(readlink -f "$dst")"
        if [ "$src_real" = "$dst_real" ]; then
            return 0
        fi
    fi

    cp -f "$src" "$dst"
}

gen_solve_stub() {
    local solve_path="$1"
    local bin_name="$2"
    local libc_name="$3"
    local ld_name="$4"

    cat > "$solve_path" <<EOF
#!/usr/bin/env python3
from pwn import *

exe = ELF("./${bin_name}", checksec=False)
libc = ELF("./${libc_name}", checksec=False)
ld = "./${ld_name}"

context.binary = exe
context.log_level = "debug"

def start(argv=[], *a, **kw):
    if args.GDB:
        return gdb.debug([exe.path] + argv, gdbscript=gdbscript, *a, **kw)
    elif args.REMOTE:
        host = args.HOST or "127.0.0.1"
        port = int(args.PORT or 1337)
        return remote(host, port)
    else:
        return process([exe.path] + argv, *a, **kw)

gdbscript = """
continue
""".strip()

io = start()

io.interactive()
EOF
    chmod +x "$solve_path"
}

print_separator() {
    printf '%s\n' '------------------------------------------------------------'
}

run_checksec() {
    local target="$1"
    msg "checksec output:"
    checksec --file="$target"
}

emit_bash_completion() {
    cat <<'EOF'
_pwninit_sh_completion() {
    local cur prev
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"

    case "$prev" in
        --bin|--libc|--ld|--out)
            COMPREPLY=( $(compgen -f -- "$cur") )
            compopt -o filenames 2>/dev/null || true
            return 0
            ;;
    esac

    COMPREPLY=( $(compgen -W '--bin --libc --ld --out --no-stub --completion-bash -h --help' -- "$cur") )
}

complete -F _pwninit_sh_completion ./pwninit.sh
complete -F _pwninit_sh_completion pwninit.sh
complete -F _pwninit_sh_completion pwninit
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --bin)
                BIN="${2:-}"
                shift 2
                ;;
            --libc)
                LIBC="${2:-}"
                shift 2
                ;;
            --ld)
                LD="${2:-}"
                shift 2
                ;;
            --out)
                OUT="${2:-}"
                shift 2
                ;;
            --no-stub)
                NO_STUB=1
                shift
                ;;
            --completion-bash)
                PRINT_BASH_COMPLETION=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                err "unknown argument: $1"
                ;;
        esac
    done
}

main() {
    parse_args "$@"

    if [ "$PRINT_BASH_COMPLETION" -eq 1 ]; then
        emit_bash_completion
        exit 0
    fi

    need_cmd patchelf
    need_cmd file
    need_cmd readlink
    need_cmd awk
    need_cmd grep
    need_cmd sed
    need_cmd strings
    need_cmd chmod
    need_cmd cp
    need_cmd dirname
    need_cmd basename
    need_cmd mkdir
    need_cmd checksec

    ask_if_empty BIN  "bin: "
    ask_if_empty LIBC "libc: "
    ask_if_empty LD   "ld (optional, empty for auto match): "

    [ -n "$BIN" ] || err "bin is required"
    [ -n "$LIBC" ] || err "libc is required"

    [ -f "$BIN" ] || err "bin not found: $BIN"
    [ -f "$LIBC" ] || err "libc not found: $LIBC"

    BIN="$(realp "$BIN")"
    LIBC="$(realp "$LIBC")"

    local bin_arch libc_arch
    bin_arch="$(detect_arch "$BIN")"
    libc_arch="$(detect_arch "$LIBC")"

    [ "$bin_arch" != "unknown" ] || err "failed to detect binary arch"
    [ "$libc_arch" != "unknown" ] || err "failed to detect libc arch"
    [ "$bin_arch" = "$libc_arch" ] || err "arch mismatch: bin=$bin_arch libc=$libc_arch"

    local matched_line matched_dir matched_pkg matched_arch matched_bid matched_libc matched_ld

    if [ -n "$LD" ]; then
        [ -f "$LD" ] || err "ld not found: $LD"
        LD="$(realp "$LD")"
        msg "using provided ld: $LD"
    else
        msg "auto matching ld from local glibc index"
        matched_line="$(match_ld_by_buildid_then_version "$LIBC" "$libc_arch" || true)"
        [ -n "$matched_line" ] || err "failed to auto match ld for libc: $LIBC"

        IFS=$'\t' read -r matched_dir matched_pkg matched_arch matched_bid matched_libc matched_ld <<< "$matched_line"
        [ -n "$matched_ld" ] || err "matched entry has empty ld path"

        LD="$matched_ld"

        msg "matched:"
        msg "  dir:   $matched_dir"
        msg "  pkg:   $matched_pkg"
        msg "  arch:  $matched_arch"
        msg "  libc:  $matched_libc"
        msg "  ld:    $matched_ld"
    fi

    local bin_dir bin_base out_path work_dir
    bin_dir="$(dirname "$BIN")"
    bin_base="$(basename "$BIN")"

    if [ -n "$OUT" ]; then
        out_path="$OUT"
    else
        out_path="${bin_dir}/${bin_base}_patched"
    fi

    mkdir -p "$(dirname "$out_path")"
    out_path="$(realpath -m "$out_path")"
    work_dir="$(dirname "$out_path")"

    local local_libc local_ld
    local_libc="${work_dir}/$(basename "$LIBC")"
    local_ld="${work_dir}/$(basename "$LD")"

    msg "setting $BIN executable"
    chmod +x "$BIN"

    msg "copying libc to $local_libc"
    copy_if_needed "$LIBC" "$local_libc"

    msg "copying ld to $local_ld"
    copy_if_needed "$LD" "$local_ld"

    msg "setting $local_ld executable"
    chmod +x "$local_ld"

    msg "copying $BIN to $out_path"
    copy_if_needed "$BIN" "$out_path"
    chmod +x "$out_path"

    msg "running patchelf on $out_path"
    patchelf --set-interpreter "./$(basename "$local_ld")" "$out_path"
    patchelf --set-rpath '$ORIGIN' "$out_path"

    local needed_libc
    needed_libc="$(patchelf --print-needed "$out_path" | grep -m1 '^libc\.so\.6$' || true)"
    if [ -n "$needed_libc" ]; then
        patchelf --replace-needed libc.so.6 "$(basename "$local_libc")" "$out_path"
    fi

    local solve_path=""
    if [ "$NO_STUB" -eq 0 ]; then
        solve_path="${work_dir}/solve.py"
        msg "writing solve.py stub"
        gen_solve_stub "$solve_path" "$(basename "$out_path")" "$(basename "$local_libc")" "$(basename "$local_ld")"
    fi

    print_separator
    msg "Patch completed successfully."
    if [ "$NO_STUB" -eq 0 ]; then
        msg "Template has been written."
        msg "Template path: $solve_path"
    else
        msg "Template generation was skipped."
    fi
    msg "Patched ELF: $out_path"
    msg "Local libc: $local_libc"
    msg "Local ld: $local_ld"
    print_separator
    run_checksec "$out_path"
}

main "$@"
