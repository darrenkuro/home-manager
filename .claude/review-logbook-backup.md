# Review: nightly logbook-backup (2026-12-26)

Status: review done, verdict PASS with follow-ups. Fixed the same day, each with a test:

| Finding | Commit    | Fix                                                                                         |
| ------- | --------- | ------------------------------------------------------------------------------------------- |
| 1       | `365354d` | `.backup` inside one read transaction: page-exact, and no restart when others commit        |
| 2       | `c1099d1` | a future-dated newest archive fails the run, nothing pruned                                 |
| 3       | `e5508a6` | fails without entries or things, or under half the last archive; `--accept-smaller`         |
| 5       | `7fddd03` | `✗ never ran` once the installed plist is two periods old                                   |
| 8       | `12a8185` | fails when the Dropbox backup folder is missing                                             |
| 6, 9    | `28329dd` | own names only (empty files not checked); a db put back with an old mtime counts as changed |

Open:

- 4: shells opened before 2026-12-26 still hold the old function, which can delete `logbook-2026-12-25.db`. Darren:
  close them after `re`, or rename the file to `keep-logbook-2026-12-25.db`.
- 6, rest: an empty file with an archive's name is still trusted as the last archive.
- 7: one extra archive after an app was killed with a WAL left. 9, rest: a removed db is not seen.
- 10: a killed run leaves its copy in `$TMPDIR`; a clock set back by less than a day can prune the new archive.
- 11: `doctor` still counts a stray `.partial` and the old files as backups (the status size is fixed in `28329dd`).
- 12: the `.md` and `.json` files at the top of the data folder are in no archive.
- Everything under "Not checked" but the 2 GB run (scratch copy, under 40 s, with a writer committing).

Commits reviewed: `e2265d9`, `90e07f1`, `56b2aa6`. All tests ran on invented databases under a fake
`HOME` in scratch, a fake `ssh` in front (the status store was never reached), the built job wrapper
from `nix build .#homeConfigurations.mac.activationPackage --no-link`. No switch, no real run, no
`launchctl` on the job (one read-only `launchctl print`: not loaded, as expected before `re`).

## What holds

- Pruning touches only `logbook-YYYY-MM-DD-HHMMSS.tar.zst` and `logbook-files-YYYY-MM-DD-HHMMSS.tgz`.
  Survived: day-only names (`logbook-2026-12-25.db`, `logbook-files-2026-12-25.tgz`), `keep-*`,
  `files-…Z.tgz`, json, conflicted copies, `.bak`, `.partial`, a wrong-length time, an impossible
  date, a folder with an archive's name. A symlink with an archive's name lost only the link.
- Retention is as documented: 3 newest + newest of 2 earlier weeks (db), 1 + 1 (files). The result
  depends on the names only, not on today's date, so a run without a new archive deletes nothing new.
- Prune is reached only after a successful pack. Each of these returned 1, reported `fail`, left the
  backup folder untouched and the temp dir empty: no zstd, zstd failing, zstd output cut short with
  exit 0 (caught by `zstd -t`), corrupt database (quick_check), no database, unreadable data folder,
  read-only target, temp volume full (at `.backup` and at tar), target volume full (no `.partial` left).
- Consistency: with a writer committing every 0.3 s on one open connection, the restored copy passed
  `integrity_check` and the two-row transfer invariant. Same when the job was stopped 5 s mid-run
  (sleep stand-in); the writes made meanwhile were picked up by the next run.
- Change detection: a write that is only in the WAL, a write after the run started, a nested file
  edit, a file moved in with an old mtime, a deleted file: all seen. Empty WAL: not a change.
- Two runs 1.3 s apart: two good archives, retention applied once. Same second: one good archive, the
  other run exits 1.
- TERM on the job: nothing half-written in the target. KILL: the next run works.
- Host: `launchd.agents` holds `logbook-backup` only for `mac` (home and darwin configurations);
  `mac-work`, `ft`, `hetzner`: none, and no zstd package. Build: exit 0. `scripts/check.sh --fast`:
  green. `dprint check` on the changed files: clean.
- Until `re`: new shells already load the new function from the checkout and zstd is not on PATH, so
  a manual run prints "zstd is not on PATH; it comes with the next rebuild (run: re)", returns 1,
  writes and prunes nothing. Side effect: it reports `fail` to the status store (3-day lifetime).
- Online-only files: only names and `stat` are used (`find -newer`, `du`); on the real folder the two
  dataless archives stayed dataless after exactly those calls. Nothing reads an archive back.
  Stage and target are on one volume, so placing an archive is a rename.
- First real run as it stands today: no file under `files/` or `sources/` is newer than
  `logbook-files-2026-12-25.tgz`, so only the db archive is written.
- doctor: exit 1 or 127 → `✗ last exit N`; not loaded → `✗ not loaded`; log older than 2 days
  (Mac off, never fired, hung run) → `✗ log last written`; before `re` → no line.

## Findings

Medium

1. `functions/logbook-backup.sh:143` `.backup` restarts whenever another process commits. On a
   300 MB database with a commit every 50 ms it had not finished after 90 s (0.7 s idle; every 0.5 s:
   2 s). The real one takes several seconds per pass, so a bulk import running at 03:30 or at wake
   hangs the job; doctor says so only after 2 days. Fix: `vacuum into` (one read snapshot), or a time
   limit that fails.
2. `:72-75` the reference is the newest archive by name, compared by mtime. An archive made while
   the clock was ahead (name and mtime in the future) makes every later run say "unchanged", exit 0,
   doctor green, until that date. Fix: an archive stamped later than now is an error, not a reference.
3. `:146` an emptied `logbook.db` (0 bytes) passes quick_check, is archived, reported ok, and takes a
   slot: after 3 changed nights the dailies are all bad, after about 3 weeks all five. Fix: fail,
   without pruning, when the copy is far smaller than the last one or a core table is missing.
4. Not in the commits: a shell opened before today still holds the old function
   (`_keep_latest 2 logbook-[0-9]*.db`). Two runs there on different days deleted
   `logbook-2026-12-25.db` in the test. Renamed `keep-logbook-2026-12-25.db` it survived three runs,
   and the new code leaves it alone too. Darren: rename it, or restart every shell after `re`.

Low

5. `functions/doctor.sh:669` loaded but never run: `▲ can't tell (no log …)`, never `✗`, however long.
6. `:52,72,84` `_logbook_newest` takes any `logbook-[0-9]*.tar.zst`; a foreign
   `logbook-20261105-033000.tar.zst` became the reference and the `--keep` target. Use the strict
   pattern there too. Three empty files as the newest archives are trusted the same way (exit 0).
7. App killed with a WAL left: the backup's own close checkpoints it, so the next run writes one
   more full archive without any change.
8. `:107` no Dropbox folder: `mkdir -p` makes a local one and the run reports ok.
9. `:75` a db replaced, added or removed with an older mtime (a restore with `tar -x`) is not seen.
10. KILL, or a closed stdout, leaves the stage (a plain copy of the db, mode 700) in `$TMPDIR`. Clock
    set back: the new archive is pruned in the run that wrote it.
11. `doctor.sh:685` `*logbook-[0-9]*` counts a stray `.partial` and the legacy files as fresh backups.
    The status message shows the on-disk size, which is near zero for an online-only archive.
12. Scope, as before: the data folder's top level holds 46 `.md` and 2 `.json` files (4 MB), ignored
    by git and in no archive. The archive is never unpacked: quick_check on the copy, then `zstd -t`.

## Not checked

- Anything under real launchd: the privacy prompt for Documents and Dropbox, firing after sleep, the
  Login Items name, `ssh hetzner` from the job.
- Deleting or renaming a real online-only file; Dropbox upload and how it treats mtimes.
- A real 2 GB run (time, temp space: about 2.7 GB plus 1 GB when the attachments change).

## Scratch to delete

`/private/tmp/claude-501/s/248949746760/scratchpad/rv-backup/` (7 GB by `du`, with `full.dmg`,
detached). The harness ran `/bin/rm` on invented files there to simulate deletions.
