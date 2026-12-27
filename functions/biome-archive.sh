INSTALL_TAG=(MAC)
INSTALL_PROFILE=(PERSONAL)
REQUIRED_TOOLS=(python3 sqlite3 tar)
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# biome-archive — copy the activity history macOS keeps for about 28 days (app
# time, media and websites on this Mac and the iPhone) to Dropbox before it is
# gone. Run by hand, every 3 weeks at most; nothing is scheduled.
#
#   biome-archive   one new folder in _processing/logbook-intake/biome (~100 MB, ~1 min)
#
# Runs the mac-activity skill's scripts/snapshot-biome.sh, which says what is in
# the folder. Copies only: `logbook import biome` is a separate step. INTAKE=<dir>
# writes to <dir>/biome instead.
# ─────────────────────────────────────────────────────────────────────────────
biome-archive() {
    _help "$0" "$@" && return 0
    _flags "biome-archive" -- "$@" || return
    local script="${CLAUDE_CONFIG_DIR:-$HOME/.config/claude}/skills/mac-activity/scripts/snapshot-biome.sh"
    local out dir days first last
    if [ ! -x "$script" ]; then
        echo "biome-archive: no $script; it comes with the next rebuild (run: re)" >&2
        return 1
    fi
    echo "copying, about a minute…"
    if ! out=$("$script"); then
        echo "biome-archive: failed, nothing archived (the reason is above)" >&2
        return 1
    fi
    dir=$(printf '%s\n' "$out" | grep -m 1 '^/')
    # first and last record of the streams Logbook imports (UTC days; other streams keep odd dates)
    days=$(awk -F'\t' '$1 ~ /^(Media\.NowPlaying|App\.InFocus|App\.WebUsage|ScreenTime\.AppUsage)$/ && $6 != "None" {
        if (first == "" || $6 < first) first = $6
        if ($7 > last) last = $7
    } END { if (first != "") print substr(first, 1, 10), substr(last, 1, 10) }' "$dir/manifest.tsv")
    if [ -z "$days" ]; then
        echo "biome-archive: $dir holds no app, media or website records; do not count on it" >&2
        return 1
    fi
    first=${days% *} last=${days#* }
    # 21 days: a week before the first unarchived day is dropped
    echo "saved $(_tildify "$dir") ($(du -sh "$dir" | cut -f1 | tr -d ' ')), $first to $last; run again by $(/bin/date -j -v+21d -f %F "$last" +%F)"
}
