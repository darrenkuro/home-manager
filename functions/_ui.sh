# Shared terminal-UI helpers for every functions/*.sh command.
#
# Underscore-prefixed → skipped by the source.sh auto-load loop and sourced
# explicitly right after _preamble.sh (same pattern, see _preamble.sh header).
#
# Colors are globals so command bodies can use them inline ($_C_DIM …) without
# each function redeclaring its own palette. $'…' makes them real ESC bytes, so
# they render whether printf sees them via %b or %s.
typeset -g _C_CYAN=$'\033[0;36m' _C_GREEN=$'\033[0;32m' _C_RED=$'\033[0;31m' _C_YELLOW=$'\033[0;33m' \
    _C_DIM=$'\033[2m' _C_RESET=$'\033[0m' _C_BOLD=$'\033[1m'

_header() { printf '\n%b━━━%b %b%s%b\n' "$_C_CYAN" "$_C_RESET" "$_C_BOLD" "$1" "$_C_RESET"; }
_task() { printf '  %b○%b %s' "$_C_DIM" "$_C_RESET" "$1"; }
# \r alone only rewinds the cursor — \033[K erases to end of line so a _done/_skip
# shorter than its _task text does not leave the task's tail visible.
_done() { printf '\r\033[K  %b●%b %s\n' "$_C_GREEN" "$_C_RESET" "$1"; }
_fail() { printf '\r\033[K  %b✗%b %s\n' "$_C_RED" "$_C_RESET" "$1"; }
_skip() { printf '\r\033[K  %b○%b %s %b(skipped)%b\n' "$_C_YELLOW" "$_C_RESET" "$1" "$_C_DIM" "$_C_RESET"; }
_warn() { printf '  %b▲%b %s\n' "$_C_YELLOW" "$_C_RESET" "$1"; }
_item() { printf '    %b→%b %s\n' "$_C_DIM" "$_C_RESET" "$1"; }

# Paths the backup/restore commands share (anki-backup, anki-restore, logbook-backup)
typeset -g _BACKUP_ROOT="$HOME/Library/CloudStorage/Dropbox/_backup/claude" \
    _ANKI_PROFILE="$HOME/Library/Application Support/Anki2/Darren Kuro"

# tilde-abbreviate a path for display. Not `_tilde`: zsh's completion system owns
# that name (it completes ~<TAB>), and ours replaced it.
# shellcheck disable=SC2088  # the ~ is display text, never expanded
_tildify() { case "$1" in "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;; *) printf '%s' "$1" ;; esac; }

# seconds as a short span: 42m, 5h, 3d
_span() {
    if [ "$1" -lt 7200 ]; then
        printf '%dm' $(($1 / 60))
    elif [ "$1" -lt 172800 ]; then
        printf '%dh' $(($1 / 3600))
    else
        printf '%dd' $(($1 / 86400))
    fi
}

# _keep_latest <n> <file>…: delete all but the <n> newest files (by mtime) with
# /bin/rm (rm is aliased to trash), printing "pruned : <name>" for each. Fewer
# than <n>+1 files, none included, deletes nothing.
_keep_latest() {
    local n=$1 old
    shift
    # an empty or negative count would make tail list, and the loop delete, every file
    if ! [ "$n" -ge 1 ] 2> /dev/null; then
        echo "_keep_latest: the count must be 1 or more, got '$n'" >&2
        return 2
    fi
    [ $# -gt "$n" ] || return 0
    command ls -td -- "$@" | tail -n +$((n + 1)) | while IFS= read -r old; do
        /bin/rm -f -- "$old"
        echo "pruned : ${old##*/}"
    done
}

# _status_put <check> <level> <ttl> <msg>: report one check to the Hetzner status
# store (dev/server-infra scripts/status) as host lowercase $HM_NAME; personal
# profile only. The message goes on stdin, so the remote shell never parses it.
# Offline or status-put not installed there: silent, at most 5 s (10 s more if the
# link drops mid-call). Always returns 0.
_status_put() {
    [ "${HM_PROFILE-}" = PERSONAL ] || return 0
    printf '%s' "$4" | ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 \
        -o ServerAliveCountMax=2 hetzner status-put \
        "$(printf '%s' "${HM_NAME:-mac}" | tr '[:upper:]' '[:lower:]')" "$1" "$2" "$3" - > /dev/null 2>&1
    return 0
}

# _flags <usage> <var>=<--long>[,<-s>]… -- "$@": set each named variable (declared
# `local <var>=false` by the caller) to true when one of its flags is given; any
# other argument prints "usage: <usage>" on stderr and returns 2.
#   _flags "tidy [--dry-run] [--ds-store]" dry_run=--dry-run,-n ds_store=--ds-store -- "$@" || return
_flags() {
    local _fl_usage=$1 _fl_spec _fl_arg _fl_hit
    local -a _fl_specs=()
    shift
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
        # a misspelled name would leave the caller's variable false: -n would run for real
        if ! eval "[ -n \"\${${1%%=*}+set}\" ]"; then
            echo "_flags: ${1%%=*} is not declared by the caller" >&2
            return 2
        fi
        _fl_specs+=("$1")
        shift
    done
    shift
    for _fl_arg in "$@"; do
        _fl_hit=""
        case "$_fl_arg" in
            *,*) ;; # a comma would match across two names below
            *)
                for _fl_spec in "${_fl_specs[@]}"; do
                    case ",${_fl_spec#*=}," in *",$_fl_arg,"*) _fl_hit=${_fl_spec%%=*} && break ;; esac
                done
                ;;
        esac
        if [ -z "$_fl_hit" ]; then
            echo "usage: $_fl_usage" >&2
            return 2
        fi
        eval "$_fl_hit=true"
    done
}

# _help <command> "$@": print <command>'s header comment and return 0 when the first
# argument is -h or --help, else return 1. Every public command starts with
#   _help "$0" "$@" && return 0
# The header is the comment block right above `<command>() {`, or the file's first
# comment block when nothing sits right above it; rule lines (# ───) and shellcheck
# directives are left out. Builtins only, so it runs before any side effect.
# shellcheck disable=SC2154  # functions_source is zsh's map of function → defining file
_help() {
    case "${2-}" in -h | --help) ;; *) return 1 ;; esac
    local file="${functions_source[$1]-}" line block="" first="" gap="" found=false
    if [ -r "$file" ]; then
        while IFS= read -r line; do
            case "$line" in
                "$1() {"*) found=true && break ;;
                "# ─"* | "# shellcheck"*) ;;
                "#"*)
                    line=${line#\#} && line=${line# }
                    if [ -z "$line" ]; then
                        [ -n "$block" ] && gap+=$'\n'
                    else
                        block+="$gap$line"$'\n' && gap=""
                    fi
                    ;;
                *)
                    [ -z "$first" ] && first=$block
                    block="" gap=""
                    ;;
            esac
        done < "$file"
    fi
    $found && [ -z "$block" ] && block=$first
    $found && [ -n "$block" ] || block="$1: no header comment found"$'\n'
    printf '%s' "$block"
    return 0
}
