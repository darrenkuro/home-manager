# Phase 10: hm (one table)

Status: group A applied 2026-12-20 (rows 3, 4, 10, 12, 13, 15, 16 in hm `ac98393`..`6672848`, pushed; row 19 had no todo line to drop; row 10 lands with `! re`); rest proposed. Since then: row 5 done by Darren (work iMac `sure`, system-17, 2026-12-20); row 16's cutover done (poly-engine-monitor live, data-monitor disabled); row 17 lives in `~/Documents/tasks/2026-12-apps/`; row 18 is Logbook todo A9 (`architecture-data-dir.md` there; the hm patch is no longer needed). Moved here 2026-12-20 from `tasks/2026-11-setup-cleanup/dry-runs/phase10-hm.md` (`~/Documents/tasks/_archive/2026-11-setup-cleanup.zip`).

Every open item in `~/.config/home-manager/.claude/todo.md` (13 checkboxes, the "Audit cleanup" one split by
machine), plus the hm items other todos own. Checked read-only on 2026-12-20 against the code, `git log` (HEAD
`0033627`, clean, in sync with `origin/main`), the generation links, and read-only SSH to hetzner and the work
iMac. Nothing was built, run or committed.

**Where the machines stand:**

| Machine | Last `sure` | Last `re` | Notes |
|---|---|---|---|
| MacBook | 2026-12-16 10:39 (system-56) | 2026-12-20 13:05 (gen 511, HEAD minus one docs commit) | Up to date: no darwin-side commit since 12-16 10:27 |
| work iMac | 2026-11-09 (system-16) | 2026-12-14 (gen 36, at `42dd23a` 12-13) | Missing: the darwin changes of 11-29, 12-12, 12-16 and the home changes from 12-14 on. Booted 2026-11-15 |
| hetzner | — | 2026-10-04 (gen 3, at `ea1ddc1`) | 2.5 months behind |
| ft | — | not checked (no access from here) | |

**Counts (20 rows):** do 11, park 4, drop 3, already done 2 (rows 4 and 20; the MacBook half of row 11 is done too).
**Needs the work iMac:** rows 5 and 10 (one `sure` there covers both), row 11 (VS Code restart, reboot).
**Needs `sure`:** row 5 (iMac); row 9 if built (launchd agent); row 17 (after the app picks). Rows 6, 7 (hetzner, ft) need `re` on those machines.

## Table

| # | Item | Needs | Default | Evidence (2026-12-20) |
|---|---|---|---|---|
| 1 | BTM named Login Items on the work iMac | Darren's decision (signing cert), the iMac, `sure` there | **park to 2027-03-31**: cosmetic only, and it touches the boot-critical Nix store mount daemon | `.claude/architecture-btm-work.md` Status "not started" |
| 2 | Silence BTM "App Background Activity" banners | Darren's decision, `sure` | **park to 2027-03-31**: he tabled it 2026-11-29; untested on macOS 27 | draft `configs/btm-notifications.mobileconfig` still in the tree, not installed |
| 3 | Dedup stale Notification Settings entries | Darren's go, then an agent edit (export, drop, `defaults import`, `killall cfprefsd NotificationCenter`) | **do** | Dry run rerun today (`scripts/ncprefs-dedup.py`, read-only): 113 entries, 0 duplicates, **19 stale** (uninstalled apps such as Firefox, HandBrake, Tor Browser), 2 moved (keep). Same as 11-28. The export before the import is a backup with no other way back, so it is allowed |
| 4 | Audit cleanup, MacBook part | an agent edit (tick it) | **done** | `sure` ran 2026-12-16 after the 11-29 darwin changes; `nix store info` answers (daemon, 2.34.9); old Claude Code binaries gone (only 2.1.353) |
| 5 | Apply the 11-30 and 12-16 changes (plus everything since) on the work iMac | the iMac: `sure` there | **do** | iMac `sure` 11-09, `re` 12-14: the 11-30 home part (clasp alias) landed with that `re`; the darwin part (Notion cask removal 12-16, Dock 11-29, parked pull agent 12-12) and the home changes since 12-14 (`python3`, `ft` alias, block-rebuild hook) have not. The `clasp login` caveat stays |
| 6 | Audit cleanup, hetzner | `re` on hetzner | **do** | hetzner hm at `ea1ddc1` (2026-10-04) |
| 7 | Audit cleanup, ft | `re` on ft | **do** | not checked from here |
| 8 | Close the 2026-11 audit plan | an agent edit, after rows 5–7 | **do** | `.claude/architecture-cleanup-2026-11.md` Status still "Phase 7 needs Darren"; its step 10 says set `done` and move to `_archive/` |
| 9 | Config-driven `backup` | Darren's 4 answers, an agent build, `sure` (daily launchd run) | **park to 2027-01-31**: the folder question touches student records in Dropbox (question 3) and needs his time; `backup` still runs by hand meanwhile | nothing built: `functions/backup.sh` has no config file |
| 10 | VS Code workspace trust | Darren's pick, an agent edit, `re` | **do** option 1 (`startupPrompt: "once"`, trust the parents by hand per Mac) | `configs/vscode-settings.jsonc` lines 62–63: `enabled: true`, `startupPrompt: "never"` |
| 11 | Leftovers of the tidy cache wipe | the iMac (restart VS Code, reboot) | **do** on the iMac; MacBook part **done** | MacBook booted 2026-12-02 (after the 11-28 wipe); iMac booted 2026-11-15, before its 11-30 wipe, so its daemons still hold deleted `Cache.db` files. Do it with row 5 |
| 12 | `upgrade` step 4 never seen end to end | an agent edit (note in `lessons.md`, tick), Darren's word that a new shell opened | **do** (close as likely done) | Two `upgrade` runs since the fix: lock commits `b59c129` 12-17 14:03 and `567ec8a` 12-18 20:09 were each followed by a new hm generation within a minute (506 at 14:04, 507 at 20:10), which is step 4's `re`. `lessons.md` has no note yet |
| 13 | Python version: `python3` or pin `python315` | Darren's decision | **do**: keep `python3`, close the item | `home.nix:56` `python3`, 3.14.10 on PATH; pinning only matters if campus parity (3.15.2) matters |
| 14 | Declare the remaining global keyboard shortcuts | an agent edit, `re`, a logout | **park to 2027-03-31**: undocumented ids that change between macOS versions; nothing breaks meanwhile | `modules/system/tiling-hotkeys.nix` declares 237–244 and 247 (last touched 2026-09-25); 15–26, 60, 61, 98, 164, 176, 233, 245, 246, 257–258 not declared |
| 15 | `anki-restore --profile` flag | Darren's decision | **drop**: it restores the live profile, which is the only one; build it when a second profile exists | `functions/anki-restore.sh` targets `$_ANKI_PROFILE` only |
| 16 | Hetzner `data-monitor.service` (Polymarket) | Darren's decision | **drop the item, keep the service**: it is the live collector | Active since 2026-12-13; it is the only Polymarket process, and `~/polymarket-trading-bot/data/collected/` has CSVs from this hour; poly-research's README calls that folder the only copy since 2026-07-03. Stopping it ends the Chainlink / Binance collection. Also fix the todo's `rooms-demo` line: the running containers are now `rooms-trial-prod-1` and `42tirana-web-web-1` |
| 17 | Area H external apps into `profiles/macos.nix` | Darren's picks on `scans/2026-12-01-external-apps.md`, then the dry run `dry-runs/h-external-apps.md` (not written yet), an agent edit, `sure` | **do** | owner: this folder's `todo.md` § H |
| 18 | G1: Logbook flake input and data move | no Logbook process running, the agent applies `dry-runs/area-g-hm.patch`, `! re` | **do** (year-end Track 1.11) | not applied: `flake.nix` has no `logbook` input |
| 19 | pnpm `store-dir` points at `…/store/v10` | an agent edit | **drop**: cosmetic, and pnpm 10 installs now write `…/store/v10/v3` (made today), so the path is live | `~/.config/pnpm/rc` (not hm-managed) `store-dir=…/store/v10`; pnpm 11 uses `…/store/v11` |
| 20 | Obsidian cask | — | **done** | decided keep 2026-12-20, `0033627` |

The "Temporary items" table in hm's `CLAUDE.md` is empty: nothing to remind.

## Order

1. Agent edits with no build: rows 3 (after the go), 4, 8 (after 5–7), 12, 13, 15, 16, 19 into hm's todo and lessons, one commit each.
2. Row 10: edit, commit, then `! re`.
3. On the work iMac: `sure`, restart VS Code, reboot (rows 5, 11). On hetzner and ft: `re` (rows 6, 7).
4. Rows 17 and 18 follow their own dry runs.
