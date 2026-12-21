# TODO

Defaults and park dates for the open items: `.claude/architecture-phase10-2026-12.md`.

- [ ] BTM on the work iMac (named Login Items) — plan + risks in `.claude/architecture-btm-work.md`; boot-critical (Nix store mount daemon), needs a signing-cert decision first
- [ ] Suppress BTM "App Background Activity" notifications — TABLED by Darren 2026-11-29. Draft profile `configs/btm-notifications.mobileconfig` (`com.apple.notificationsettings` → `com.apple.btmnotificationagent` off) lints OK; Apple's spec allows manual install on macOS; it works per Jamf/Hexnode admin reports (macOS 13–15), not documented by Apple and untested on 27.x. Tradeoff: silences every Background Items banner, including ones for login items you didn't add. To try: open it, approve in System Settings > General > Device Management, then `sure` (re-registers stubs, normally fires banners); a banner means it failed, so remove it and delete the draft
- [ ] Audit cleanup — MacBook part done (`sure` 2026-12-16, `nix store info` answers, old Claude Code binaries gone). Needs Darren: `re` on ft and hetzner (the iMac's `sure` of 2026-12-20, system-17, covered it there; `clasp login` once on the iMac if `~/.config/google/clasprc.json` is not synced). Then set the Status of `.claude/architecture-cleanup-2026-11.md` to done and move it to `.claude/_archive/` (2026-11-29; MacBook closed 2026-12-20)
- [ ] Config-driven `backup` — needs Darren: four answers, nothing built. Proposal: one config file (name, source, excludes, destination, frequency, copies kept), a generic folder part that skips when the newest archive is fresh, archives and prunes; Anki and Logbook stay their own parts; a daily launchd run (needs `sure`). Questions: (1) config in its own file [yes] or a table in `backup.sh`; (2) which folders besides `42tirana/tasks` (candidates `42tirana/.claude`, `cursus`, the hub database; not `resources/data`, not pushed repos; `tasks/` is 2.7 GB, 2.3 GB of it the website's dependencies: excludes matter); (3) destination: Dropbox like the others, though the task folders hold student records (misconduct reports); (4) numbers: daily, 7 copies for `tasks`. It also carries the monthly "run backup" reminder (from the Anki section): monthly, covering `anki-backup`, `logbook-backup` and the Logbook data move (logbook todo A9) (2026-11-27; merged 2026-12-19)
- [ ] Leftovers of the `tidy` cache wipes (MacBook 2026-11-28, iMac 2026-11-30; `tidy` fixed in `f950931`): ~25 daemons on each Mac still hold deleted `Cache.db` files (harmless, list with `lsof -a -nPl -u $UID +L1`); iCloud already restarted on both. Needs Darren: restart VS Code on the iMac (cpptools lost its `.browse.VC.db`), and reboot both Macs when convenient (2026-11-30)
- [ ] Work-org push block has one gap (an explicit `remote.<name>.pushurl`, flagged by `doctor`); the complete fix is on GitHub — needs Darren: ask a `42pedago` / `42learners` owner whether `pedago42tirana` can be read-only there (`docs/git-auth.md`) (2026-12-21)
- [ ] The MacBook's `~/.ssh/id_rsa` has no passphrase and the agent holds no key — needs Darren: add a passphrase or move to a new ed25519 key; and the hub's plan to vault a copy of the SSH key contradicts `docs/manual-setup.md` "one per machine, never copied": pick one and reword the other (2026-12-21)
- [ ] More `doctor` checks, each with "can't tell" (▲, not counted) rather than a false issue (2026-12-21):
  - Hetzner (personal profile, extends the `hetzner ssh` check): `systemctl --failed` empty, every container healthy, disk under 85%, no `/var/run/reboot-required`. On 2026-12-21 it would flag the reboot and sit at 82% disk (both already open in `dev/server-infra/.claude/todo.md`)
  - Scheduled jobs: each `com.darrenkuro.*` agent hm loaded on this Mac (`launchctl print gui/$UID/<label>`): loaded, last exit 0, its log written within about twice its interval. Today only the iMac runs one (`locations-archive`, every 3 h, exit 0); `tirana-pull` is parked, the Polymarket monitor is not loaded
  - Backups: flag when the newest `anki-backup` / `logbook-backup` archive is older than about 35 days (the monthly reminder in the backup item above)
- [ ] Declare the remaining global keyboard shortcuts (see below)
- [ ] Manual pass by Darren, to learn it (not for agents): read the shell-function framework end to end — `functions/_preamble.sh` and `functions/_ui.sh` (shared setup and display helpers), how a `functions/*.sh` file becomes a shell command, and one or two real functions using them (`doctor.sh`, `pull.sh`); note what is unclear here (2026-12-21)

---

## Global keyboard shortcuts

Extend the `modules/system/tiling-hotkeys.nix` pattern (per-id `defaults write -dict-add`, never the whole `AppleSymbolicHotKeys` dict — that wipes undeclared ids). Fill + halves (237, 240–243) are done. Remaining state as of 2026-03-16:

- **Disabled:** 15–26 Mission Control / Spaces · 60 previous input source · 164 Notification Center · 176 Focus · 257–258 unknown
- **Enabled:** 61 next input source `[32,49,786432]` · 98 unknown Cmd+Ctrl+/ `[47,44,1179648]` · 233 unknown Cmd+M `[109,46,1048576]` · 238 `[39,39,786432]` · 239 `[114,15,786432]` · 244 `[117,32,786432]` · 245 `[105,34,786432]` · 246 `[106,38,786432]` · 247 `[107,40,786432]`
- Modifiers: `1048576` Cmd · `786432` Ctrl+Opt · `9175040` Fn+Ctrl+Opt · `1179648` Cmd+Ctrl · `262144` Ctrl
- Caveats: ids undocumented and may change across macOS versions; may need logout/login (or `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u`)
- Per-app menu shortcuts are a separate, safe mechanism: `system.defaults.CustomUserPreferences."<bundle id>".NSUserKeyEquivalents` (`@` Cmd, `^` Ctrl, `~` Opt, `$` Shift)

---

## Anki

Decided 2026-11-27 (`.claude/_archive/architecture-anki-setup.md`): Anki stays out of hm except two shell functions, `anki-backup` (run by
hand) and `anki-restore`. The 2026-06-18 copy-in-place add-on draft is superseded (hm `programs.anki` and nixpkgs add-ons
lock the Add-ons dialog and fight Anki's updater; note types live in logbook/anki/models, pushed by `logbook sync anki --models`).

