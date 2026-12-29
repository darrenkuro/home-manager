INSTALL_TAG=(MAC)
INSTALL_PROFILE=(PERSONAL)
REQUIRED_TOOLS=(sqlite3 tar)
_check_preamble || return 0

# find patterns. Only names with a time, as logbook-backup writes them, are ever pruned; the
# attachments are also compared with an older archive that has just the day in its name
typeset -g _LOGBOOK_DAY='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' _LOGBOOK_TIME='[0-9][0-9][0-9][0-9][0-9][0-9]'
typeset -g _LOGBOOK_DB="logbook-$_LOGBOOK_DAY-$_LOGBOOK_TIME.tar.zst" _LOGBOOK_FILES="logbook-files-$_LOGBOOK_DAY*.tgz"

# ─────────────────────────────────────────────────────────────────────────────
# logbook-backup — a consistent copy of Logbook's databases and its files to
# Dropbox. Run by hand, alone or through `backup` with the others. Nothing
# changed: nothing is written.
#
#   logbook-backup            back up what changed since the newest archive, prune
#   logbook-backup --keep     the same, and mark the newest archives as kept
#   logbook-backup --dry-run  (or -n) show what would be copied
#   logbook-backup --accept-smaller
#                             archive a database without entries or things, files/ with under
#                             half of the attachments the database lists, or either archive at
#                             under half the size of the last one; all fail otherwise, so a lost
#                             database or folder never pushes the good archives out. Once
#                             accepted, the new archive is the measure for the next runs
#
# In _backup/claude/logbook:
#   logbook-<day>-<time>.tar.zst    every *.db of the data folder; the newest 3 stay,
#                                   plus the last one of each of 2 earlier weeks
#   logbook-files-<day>-<time>.tgz  files/ (or $LOGBOOK_FILES, under that name) + sources/;
#                                   the newest stays, plus the last one of an earlier week
# Any other name is never pruned: keep-* (what --keep renames to; by hand works
# too), and the names without a time from before 2026-12-26.
# Restore: tar -xf <archive> into an empty folder, with zstd on PATH.
#
# Why `.backup` and not cp: the db runs in WAL mode, so a copied file can miss
# committed pages still in logbook.db-wal; SQLite's online backup is consistent
# while Logbook is open. Data dir: $LOGBOOK_DATA, else $XDG_DATA_HOME/logbook
# (setup-cleanup Area G), else the old in-checkout $DEV/logbook/data.
# Ad-hoc pre-migration snapshots stay at the _backup/claude root (another kind).
# A real run reports ok or fail to the Hetzner status store (_status_put, stale
# after 24 days, like `backup`).
# ─────────────────────────────────────────────────────────────────────────────
logbook-backup() {
    _help "$0" "$@" && return 0
    local dry_run=false keep=false smaller=false rc newest
    _flags "logbook-backup [--dry-run] [--keep] [--accept-smaller]" dry_run=--dry-run,-n keep=--keep \
        smaller=--accept-smaller -- "$@" || return
    _logbook_backup "$dry_run" "$keep" "$smaller"
    rc=$?
    $dry_run && return "$rc"
    if [ "$rc" -eq 0 ]; then
        newest=$(_logbook_newest "$_LOGBOOK_DB")
        _status_put logbook-backup ok 2073600 "${newest##*/} $(/usr/bin/du -Ah "$newest" | cut -f1)"
    else
        _status_put logbook-backup fail 2073600 "exit $rc"
    fi
    return "$rc"
}

# _logbook_newest <pattern>: the newest archive of that name pattern, kept ones
# included, by the day and time in its name; nothing when there is none
_logbook_newest() {
    [ -d "$_BACKUP_ROOT/logbook" ] || return 0
    find "$_BACKUP_ROOT/logbook" -maxdepth 1 \( -name "$1" -o -name "keep-$1" \) |
        awk -F/ '{ n = $NF; sub(/^keep-/, "", n); print n "\t" $0 }' | LC_ALL=C sort | tail -1 | cut -f2-
}

# _logbook_reference <pattern>: the newest archive, to compare the data with. One dated in the
# future (the clock was wrong) would hide every change until that day: an error instead. Names
# are in local time, so a day of slack there for a trip across time zones.
_logbook_reference() {
    local ref day
    ref=$(_logbook_newest "$1")
    [ -n "$ref" ] || return 0
    day=${ref##*/}
    day=${day##*logbook-}
    day=${day#files-}
    if [ "$(/usr/bin/stat -f %m "$ref")" -gt "$(($(date +%s) + 60))" ] || [[ "${day:0:10}" > "$(/bin/date -v+1d +%F)" ]]; then
        echo "logbook-backup: ${ref##*/} is dated in the future; check the clock, then move that archive away" >&2
        return 1
    fi
    printf '%s\n' "$ref"
}

# _logbook_backup <dry_run> <keep> <smaller>: the backup itself, true or false
_logbook_backup() {
    local dry_run=$1 keep=$2 smaller=$3 last="" last_files="" lost=false files="" sources=""
    local src="${LOGBOOK_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/logbook}"
    [ -f "$src/logbook.db" ] || src="${DEV:-$HOME/Documents/dev}/logbook/data"
    if [ ! -f "$src/logbook.db" ]; then
        echo "logbook-backup: no logbook.db in \$LOGBOOK_DATA, ~/.local/share/logbook or \$DEV/logbook/data" >&2
        return 1
    fi
    # made here, it would be a local folder that Dropbox never uploads
    if [ ! -d "$_BACKUP_ROOT" ]; then
        echo "logbook-backup: no $_BACKUP_ROOT; is Dropbox running and linked?" >&2
        return 1
    fi
    local dst="$_BACKUP_ROOT/logbook"
    local stamp old new d db_out="" files_out="" stage
    stamp=$(date +%F-%H%M%S)
    d=${LOGBOOK_FILES:-$src/files}
    if [ -d "$d" ]; then files=$(cd "$d" && pwd -P) || return 1; fi
    if [ -d "$src/sources" ]; then sources=$src/sources; fi

    # An archive carries the time its run started, so anything newer is not in it. An empty
    # WAL only says somebody opened the db; -newercm (change time) also sees a db put back with
    # its old mtime. A find that fails must not read as "unchanged".
    old=$(_logbook_reference "$_LOGBOOK_DB") || return 1
    new=yes
    if [ -n "$old" ]; then
        new=$(find "$src/" -maxdepth 1 \( -name '*.db' -o -name '*.db-wal' -size +0 \) -newercm "$old") || return 1
    fi
    $smaller || last=$old
    if [ -n "$new" ]; then
        db_out="logbook-$stamp.tar.zst"
        echo "db     : $src/*.db ($(du -h "$src/logbook.db" | cut -f1)) → $dst/$db_out"
    else
        echo "db     : unchanged since ${old##*/}"
    fi
    old=$(_logbook_reference "$_LOGBOOK_FILES") || return 1
    d=$(_logbook_files_lost "$src/logbook.db" "$files" "$old") || return 1
    if [ -n "$d" ] && ! $smaller; then
        lost=true
        echo "logbook-backup: ${LOGBOOK_FILES:-$src/files} $d; on purpose: --accept-smaller" >&2
    elif [ -n "$d$files$sources" ]; then
        $smaller || last_files=$old
        new=yes # an accepted loss is always archived, even as an empty archive: the next runs are measured by it
        if [ -n "$old" ] && [ -z "$d" ]; then
            new=$(find ${files:+"$files"} ${sources:+"$sources"} -newer "$old" -print -quit) || return 1
        fi
        if [ -n "$new" ]; then
            files_out="logbook-files-$stamp.tgz"
            echo "files  : ${files:+$files }${sources:+$sources }→ $dst/$files_out"
        else
            echo "files  : unchanged since ${old##*/}"
        fi
    else
        echo "files  : none"
    fi
    if $dry_run; then
        echo "(dry run, nothing copied)"
        return 0
    fi
    if [ -n "$db_out" ] && ! command -v zstd > /dev/null 2>&1; then
        echo "logbook-backup: zstd is not on PATH; it comes with the next rebuild (run: re)" >&2
        return 1
    fi

    mkdir -p "$dst" || return 1
    if [ -n "$db_out$files_out" ]; then
        stage=$(mktemp -d "${TMPDIR:-/tmp}/logbook-backup.XXXXXX") || return 1
        (
            trap '/bin/rm -rf -- "$stage"' EXIT
            trap 'exit 130' INT TERM HUP
            umask 077 # private rows
            touch "$stage/started"
            [ -z "$db_out" ] || _logbook_pack_db "$src" "$stage" "$dst/$db_out" "$smaller" "$last" || exit 1
            [ -z "$files_out" ] || _logbook_pack_files "$files" "$sources" "$stage" "$dst/$files_out" "$last_files" || exit 1
        ) || return 1
    fi
    ! $lost || return 1 # after the database is safe, before anything is pruned

    if $keep; then
        for d in "$_LOGBOOK_DB" "$_LOGBOOK_FILES"; do
            old=$(_logbook_newest "$d")
            case "${old##*/}" in
                "" | keep-*) ;;
                *) mv -n -- "$old" "$dst/keep-${old##*/}" && echo "kept   : keep-${old##*/}" || return 1 ;;
            esac
        done
    fi
    find "$dst" -maxdepth 1 -name "$_LOGBOOK_DB" | _logbook_prune 3 2
    find "$dst" -maxdepth 1 -name "logbook-files-$_LOGBOOK_DAY-$_LOGBOOK_TIME.tgz" | _logbook_prune 1 1
}

# _logbook_pack_db <data dir> <stage dir> <archive> <smaller> <last archive>: a checked copy of
# every *.db, packed. Built outside Dropbox, which therefore never sees the 2 GB copy.
_logbook_pack_db() {
    local src=$1 stage=$2 out=$3 smaller=$4 last=$5 db name names=()
    mkdir "$stage/db" || return 1
    while IFS= read -r db; do
        name=${db##*/}
        # the open read transaction pins one snapshot; without it .backup starts over at every
        # commit of another process and may never end
        sqlite3 "$db" 'begin' 'select count(*) from sqlite_master' ".backup '$stage/db/$name'" > /dev/null || return 1
        # the copy inherits WAL mode, and opening it would leave -wal/-shm files beside it: one self-contained file instead
        sqlite3 "$stage/db/$name" 'pragma journal_mode = delete' > /dev/null || return 1
        if [ "$(sqlite3 "$stage/db/$name" 'pragma quick_check')" != "ok" ]; then
            echo "logbook-backup: the copy of $name failed quick_check" >&2
            return 1
        fi
        names+=("$name")
    done <<< "$(find "$src/" -maxdepth 1 -name '*.db')"
    # an emptied database is a valid one, and rows deleted without a vacuum keep the size
    if ! $smaller && [ "$(sqlite3 "$stage/db/logbook.db" \
        'select exists (select 1 from entries) and exists (select 1 from things)' 2> /dev/null)" != 1 ]; then
        echo "logbook-backup: logbook.db has no entries or no things; on purpose: --accept-smaller" >&2
        return 1
    fi
    tar --use-compress-program 'zstd -q -10 -T0' -cf "$stage/db.tar.zst" -C "$stage/db" "${names[@]}" || return 1
    zstd -q -t "$stage/db.tar.zst" || return 1
    if [ -n "$last" ] && [ "$(($(/usr/bin/stat -f %z "$stage/db.tar.zst") * 2))" -lt "$(/usr/bin/stat -f %z "$last")" ]; then
        echo "logbook-backup: the new archive is less than half of ${last##*/}; on purpose: --accept-smaller" >&2
        return 1
    fi
    _logbook_place "$stage" db.tar.zst "$out"
}

# _logbook_files_lost <database> <files folder, or nothing> <last archive, or nothing>: says so when
# under half of the attachments the database lists are there. The last archive settles it when it
# holds no more than that either: it was accepted. False when one of them cannot be read.
_logbook_files_lost() {
    local rows=0 have=0 list
    list=$(sqlite3 "$1" "select 1 from sqlite_master where type = 'table' and name = 'files'") || return 1
    if [ -n "$list" ]; then rows=$(sqlite3 "$1" 'select count(*) from files') || return 1; fi
    if [ -n "$2" ]; then
        list=$(find "$2" -type f) || return 1
        have=$(printf '%s' "$list" | grep -c '')
    fi
    [ "$((have * 2))" -lt "$rows" ] || return 0
    if [ -n "$3" ]; then
        list=$(tar -tzf "$3") || return 1
        [ "$((have * 2))" -lt "$(printf '%s\n' "$list" | grep -c '^files/.*[^/]$')" ] || return 0
    fi
    echo "holds $have of the $rows attachments in the database"
}

# _logbook_pack_files <files folder> <sources folder> <stage dir> <archive> <last archive>; either
# folder may be missing. The link gives $LOGBOOK_FILES the name files/, whatever it is called.
_logbook_pack_files() {
    local files=$1 sources=$2 stage=$3 out=$4 last=$5 args=()
    if [ -n "$files" ]; then ln -s "$files" "$stage/files" && args+=(-C "$stage" files/.) || return 1; fi
    if [ -n "$sources" ]; then args+=(-C "${sources%/*}" sources); fi
    [ ${#args[@]} -gt 0 ] || args=(-T /dev/null)
    tar -czf "$stage/files.tgz" "${args[@]}" || return 1
    if [ -n "$last" ] && [ "$(($(/usr/bin/stat -f %z "$stage/files.tgz") * 2))" -lt "$(/usr/bin/stat -f %z "$last")" ]; then
        echo "logbook-backup: the new archive is less than half of ${last##*/}; on purpose: --accept-smaller" >&2
        return 1
    fi
    _logbook_place "$stage" files.tgz "$out"
}

# _logbook_place <stage dir> <name> <archive>: date it at the start of the run, then move it in
# under a hidden name and rename, so a half-written file never has an archive's name
_logbook_place() {
    local part="${3%/*}/.${3##*/}.partial"
    touch -r "$1/started" "$1/$2" && mv -f "$1/$2" "$part" && mv -n "$part" "$3" || return 1
    echo "done   : ${3##*/} ($(du -h "$3" | cut -f1))"
}

# _logbook_prune <recent> <weeks>: of the archives named on stdin, keep the <recent> newest and
# the newest one of each of <weeks> earlier weeks; delete the rest with /bin/rm (rm is aliased
# to trash). A name without a readable day stays.
_logbook_prune() {
    local recent=$1 weeks=$2 seen=" " file day week
    LC_ALL=C sort -r | while IFS= read -r file; do
        day=${file##*/logbook-}
        day=${day#files-}
        week=$(/bin/date -j -f %Y-%m-%d "${day:0:10}" +%G-%V 2> /dev/null) || continue
        if [ "$recent" -gt 0 ]; then
            recent=$((recent - 1))
        elif [ "$weeks" -gt 0 ] && [ "${seen#* "$week" }" = "$seen" ]; then
            weeks=$((weeks - 1))
        else
            /bin/rm -f -- "$file" && echo "pruned : ${file##*/}"
            continue
        fi
        seen="$seen$week "
    done
}
