INSTALL_TAG=(MAC)
INSTALL_PROFILE=(PERSONAL)
REQUIRED_TOOLS=(python3 sqlite3 tar)
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# biome-archive — copy what this Mac records and later drops to Dropbox: Biome's
# activity history (app time, media and websites, iPhone included; kept about 28
# days) and the history database of every browser profile (90 days or more). Run
# by hand every 3 weeks at most, alone or through `backup`.
#
#   biome-archive            one new folder each in _processing/logbook-intake/{biome,browsers}
#                            (~100 MB + ~12 MB, ~1 min); a part whose newest good copy is under
#                            7 days old is left as it is
#   biome-archive --force    copy both anyway
#   biome-archive --dry-run  (or -n) say what would be copied
#
# Runs the mac-activity skill's scripts/snapshot-biome.sh and snapshot-browsers.py,
# which say what is in the folders. Copies only: the imports into Logbook are
# separate steps. INTAKE=<dir> replaces logbook-intake.
# ─────────────────────────────────────────────────────────────────────────────
biome-archive() {
    _help "$0" "$@" && return 0
    local dry_run=false force=false
    _flags "biome-archive [--dry-run] [--force]" dry_run=--dry-run,-n force=--force -- "$@" || return
    local scripts="${CLAUDE_CONFIG_DIR:-$HOME/.config/claude}/skills/mac-activity/scripts"
    local intake="${INTAKE:-$HOME/Library/CloudStorage/Dropbox/_processing/logbook-intake}"
    local part script out dir days line="" by="" failed=0
    for part in biome browsers; do
        script="$scripts/snapshot-biome.sh"
        [ "$part" = biome ] || script="$scripts/snapshot-browsers.py"
        [ -z "$line" ] || line="$line; "
        dir=""
        $force || dir=$(_biome_archive_recent "$intake/$part")
        if [ -n "$dir" ]; then
            days=$(_biome_archive_days "$dir")
            line="$line$part: nothing copied, the copy of $(_biome_archive_made "$dir" +%F) (${days% *} to ${days#* }) is under 7 days old"
        elif [ ! -x "$script" ]; then
            echo "biome-archive: no $script; it comes with the next rebuild (run: re)" >&2
            line="$line$part: FAILED, nothing copied" failed=1
            continue
        elif $dry_run; then
            line="$line$part: would be copied"
            continue
        else
            echo "copying $part…"
            if ! out=$(INTAKE="$intake" "$script"); then
                line="$line$part: FAILED, nothing copied" failed=1
                continue
            fi
            dir=$(printf '%s\n' "$out" | grep -m 1 '^/')
            days=$(_biome_archive_days "$dir")
            if [ -z "$days" ]; then
                echo "biome-archive: no dated records in $dir; do not count on it" >&2
                line="$line$part: FAILED, an empty copy" failed=1
                continue
            fi
            line="$line$part: saved $(_tildify "$dir") ($(du -sh "$dir" | cut -f1 | tr -d ' ')), ${days% *} to ${days#* }"
        fi
        # Biome sets the date, it drops data first: 21 days on, a week before the first uncopied day goes
        [ "$part" = browsers ] || by="; run again by $(/bin/date -j -v+21d -f %F "${days#* }" +%F)"
    done
    echo "$line$by"
    return $failed
}

# _biome_archive_made <copy> <date format>: when it was made, from the UTC time in its name
_biome_archive_made() {
    /bin/date -j -r "$(/bin/date -j -u -f %Y%m%dT%H%M%SZ "${1##*/}" +%s 2> /dev/null || echo x)" "$2" 2> /dev/null
}

# _biome_archive_days <copy>: "<first> <last>" UTC day in its manifest, nothing when it holds no
# dated record. Of Biome only the streams Logbook imports count: others carry odd dates.
_biome_archive_days() {
    [ -r "$1/manifest.tsv" ] || return 0
    awk -F'\t' 'NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; biome = $1 == "stream"; next }
        biome && $1 !~ /^(Media\.NowPlaying|App\.InFocus|App\.WebUsage|ScreenTime\.AppUsage)$/ { next }
        $col["first_utc"] != "None" {
            if (first == "" || $col["first_utc"] < first) first = $col["first_utc"]
            if ($col["last_utc"] > last) last = $col["last_utc"]
        }
        END { if (first != "") print substr(first, 1, 10), substr(last, 1, 10) }' "$1/manifest.tsv"
}

# _biome_archive_recent <folder>: its newest good copy when that is under 7 days old, else nothing.
# Good: every file its SHA256SUMS (written last) names is there, and the manifest has dated records.
# A copy dated in the future (the clock was wrong) is passed over, it would block every run until then.
_biome_archive_recent() {
    local dir file made
    [ -d "$1" ] || return 0
    find "$1" -maxdepth 1 -type d -name '2*T*Z' | LC_ALL=C sort -r | while IFS= read -r dir; do
        made=$(_biome_archive_made "$dir" +%s)
        [ -n "$made" ] && [ "$made" -le "$(date +%s)" ] || continue
        [ -s "$dir/SHA256SUMS" ] && [ -n "$(_biome_archive_days "$dir")" ] || continue
        while read -r _ file; do [ -s "$dir/$file" ] || continue 2; done < "$dir/SHA256SUMS"
        [ $(($(date +%s) - made)) -ge 604800 ] || printf '%s\n' "$dir"
        break
    done
}
