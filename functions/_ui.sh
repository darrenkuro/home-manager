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
