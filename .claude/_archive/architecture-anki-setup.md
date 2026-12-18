# Anki setup: reproducible without home-manager

Moved here 2026-12-19 from the closed task folder `~/Documents/tasks/2026-11-anki-setup` (its context is folded in below).

Status: done (2026-11-28: `anki-backup` and `anki-restore` shipped by hm `cbf55f8`, `3beddca`, deployed and in use; follow-ups in hm `.claude/todo.md` § Anki and Logbook todo H11)

## Decision so far

Darren (2026-11-27): Anki stays out of hm, and restore should be "overwrite the files", not a pipeline.

## The facts that make it simple (verified 2026-11-27)

- Everything except media lives in one SQLite file, `Anki2/Darren Kuro/collection.anki2`: notes, cards,
  scheduling, the review log, note types with their templates **and CSS**, deck presets (FSRS included).
- Anki writes a full snapshot of that file every 30 min while open and on close: `backups/backup-*.colpkg`
  (a zip; `collection.anki21b` inside is the SQLite file, zstd-compressed). Test on the 2026-11-26 22:09 backup,
  decompressed in a scratch dir: valid SQLite, 1,044 notes, 3,889 cards, 12,365 revlog rows, 6 note types
  (CSS inside), 21 templates, 5 deck presets. Its `media` map is empty: backups carry no media.
- Media is plain files in `collection.media/` (17 MB, 861 files).

## Backup: a shell function, run by hand (Darren, 2026-11-27: no scheduled job)

hm `functions/anki-backup.sh` (the house pattern: `INSTALL_TAG=(mac)`, `_preamble.sh` dependency check), ~15 lines:
copy the newest `backups/*.colpkg` → `Dropbox/_backup/claude/anki/`, keep the latest 2; `rsync -a --delete
collection.media/` → `Dropbox/_backup/claude/anki/collection.media/`. Copying a finished backup file is safe while Anki
runs; the live `collection.anki2` is never touched. A recurring task (monthly) reminds to run it; nothing runs on its own.

## Restore: `anki-restore [backup.colpkg]` (hm `functions/anki-restore.sh`, next to the backup function)

1. Quit Anki; wait until `pgrep -x Anki` is empty.
2. Move the current `collection.anki2*` and `collection.media.db2` aside to `Dropbox/_backup/claude/anki-prerestore-<date>/`.
3. `unzip -p <backup> collection.anki21b | zstd -d > collection.anki2` (zstd via `nix run nixpkgs#zstd`).
4. `rsync` the media mirror back into `collection.media/`. Anki rebuilds `collection.media.db2` itself.
5. Open Anki. Then choose the direction once:
   - AnkiWeb is fine (local was broken): just sync; AnkiWeb's newer changes, the phone's reviews included, come
     down. For a broken local copy, **Download from AnkiWeb** without a backup is even simpler.
   - AnkiWeb is the broken side: Preferences › Syncing › "force changes in one direction" → **Upload**, then
     **Download** on the phone. (Anki's own File › Import of a `.colpkg` sets this automatically; a raw file copy
     doesn't, so the choice is explicit.)

Same result with no script: Anki's File › Import › the `.colpkg`, then copy media back.

Templates and CSS come back with the file. `logbook sync anki --models` only matters when the repo copy is newer
than the backup.

## One-time cleanup

- `media.trash`: 120 MB of the profile's 156 MB; empty it with Anki quit.

## Dropped from the first draft

`logbook anki restore`, `--replay` of reviews, `anki/presets.json`: not needed once the backup file is the restore
unit. Logbook keeps every review anyway.

## Context (from the task folder)

Status: design proposed 2026-11-27, simplified the same day (file-level restore), awaiting Darren.

### Findings (2026-11-27)

- Anki 26.9.4 (Homebrew cask, `hm/profiles/macos.nix`); profile `Darren Kuro`; `Anki2/` 156 MB: collection
  2.9 MB, media 17 MB (861 files), backups 13 MB (24 `.colpkg`, no media), `media.trash` 120 MB.
- Add-ons: AnkiConnect `2055492159` (stock config, newer than nixpkgs' 25.11.9.0), Review Heatmap `1771074083`,
  `type_combine` (symlink → `dev/anki-type-combine/src`). No custom add-on config.
- hm `programs.anki` (home-manager `modules/programs/anki/`, 2025-07): builds `prefs21.db` in the store and
  symlinks it read-only, injects add-ons that block profile/prefs changes, requires `pkgs.anki.withAddons`; on
  darwin `pkgs.anki` has no `Anki.app` and the locked 26.09.3 is not cached. Issues #8250, #9372.
- Headless restore: `RustBackend.import_collection_package(col_path, backup_path, media_folder, media_db)` (rslib
  `backend/import_export.rs`, needs a closed collection); PyPI `anki` 26.9.4 has macOS arm64 wheels.
- AnkiConnect (installed) has `insertReviews`, `saveDeckConfig`, `getDeckConfig`, `importPackage` (`.apkg` merge
  only, not a `.colpkg` replace).
- Logbook pulled reviews store revlog id, grade, duration, time; not the Anki card id or template.
- hm `.claude/todo.md` § Anki holds a reverted 2026-06-18 copy-in-place add-on draft.

### Decisions

- 2026-11-27 Anki stays out of hm except a backup job (Darren).

### Sessions

- 2026-11-27: research (hm module, nixpkgs, Anki restore API), design written.
- 2026-11-27: Darren found the restore pipeline too complex; redesigned as backup-file overwrite. Verified a
  decompressed `.colpkg` holds the whole collection (CSS, templates, presets, revlog), no media.
- 2026-11-27 (night): no scheduled job (Darren); `anki-backup` and `anki-restore` written as hm shell functions
  (`~/.config/home-manager/functions/`), hm todo § Anki rewritten.
- 2026-11-27: first `anki-backup` run failed: the interactive `ls` alias (eza) reads `-t` as `--time`, and `rm` is aliased to `trash`; fixed in hm `3beddca` (`command ls`, `/bin/rm`, as `tidy` does), then the run copied 1 colpkg + media.
