INSTALL_TAG=(MAC)
INSTALL_PROFILE=(PERSONAL)
REQUIRED_TOOLS=(rsync)
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# anki-backup — copy Anki's own newest collection backup and the media folder to
# Dropbox. Run by hand (a recurring task reminds); nothing is scheduled.
#
#   anki-backup            copy the newest backups/*.colpkg (keep the latest 2
#                          in Dropbox) and rsync collection.media/
#   anki-backup --dry-run  (or -n) show what would be copied
#
# Why this and not an export: Anki writes backups/*.colpkg whole, every 30 min
# while open and on close, so copying one is safe while Anki runs; AnkiConnect's
# exportPackage forces a one-way AnkiWeb sync. The automatic backups carry no
# media, hence the rsync. The live collection.anki2 is never touched.
# Restore: `anki-restore`. Design: hm `.claude/_archive/architecture-anki-setup.md`.
# A real run reports ok or fail to the Hetzner status store (_status_put, stale
# after 35 days, the age doctor flags).
# ─────────────────────────────────────────────────────────────────────────────
anki-backup() {
    _help "$0" "$@" && return 0
    local dry_run=false rc
    local -a kept
    _flags "anki-backup [--dry-run]" dry_run=--dry-run,-n -- "$@" || return
    _anki_backup "$dry_run"
    rc=$?
    $dry_run && return "$rc"
    if [ "$rc" -eq 0 ]; then
        kept=("$_BACKUP_ROOT/anki"/backup-*.colpkg(N.om)) # newest first
        _status_put anki-backup ok 3024000 "${${kept[1]-}##*/}"
    else
        _status_put anki-backup fail 3024000 "exit $rc"
    fi
    return "$rc"
}

# _anki_backup <dry_run>: the copy itself, true or false
_anki_backup() {
    local dry_run=$1
    local src="$_ANKI_PROFILE"
    local dst="$_BACKUP_ROOT/anki"
    local newest found=("$src"/backups/backup-*.colpkg(N))
    # never ls -t with no file: it would list the cwd and pick a file from there
    [ ${#found[@]} -gt 0 ] && newest=$(command ls -t -- "${found[@]}" | head -1)
    if [ -z "$newest" ]; then
        echo "anki-backup: no backups/*.colpkg in $src" >&2
        return 1
    fi
    echo "backup : ${newest##*/} ($(du -h "$newest" | cut -f1)) → $dst/"
    echo "media  : $src/collection.media/ → $dst/collection.media/ (rsync --delete)"
    if $dry_run; then
        echo "(dry run, nothing copied)"
        return 0
    fi
    mkdir -p "$dst"
    cp -p "$newest" "$dst/" || return 1
    # keep the latest 2 copies in Dropbox (retention D2 of the setup cleanup)
    _keep_latest 2 "$dst"/backup-*.colpkg
    if [ -z "$(command ls -A "$src/collection.media" 2> /dev/null)" ]; then
        echo "anki-backup: $src/collection.media is empty; refusing to mirror deletions" >&2
        return 1
    fi
    rsync -a --delete "$src/collection.media/" "$dst/collection.media/" || return 1
    echo "done   : $(command ls "$dst"/backup-*.colpkg | wc -l | tr -d ' ') backups, $(du -sh "$dst/collection.media" | cut -f1) media"
}
