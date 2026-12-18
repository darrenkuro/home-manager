# TODO

- [ ] BTM on the work iMac (named Login Items) — plan + risks in `.claude/architecture-btm-work.md`; boot-critical (Nix store mount daemon), needs a signing-cert decision first
- [ ] Suppress BTM "App Background Activity" notifications — TABLED by Darren 2026-11-29. Draft profile `configs/btm-notifications.mobileconfig` (`com.apple.notificationsettings` → `com.apple.btmnotificationagent` off) lints OK; Apple's spec allows manual install on macOS; it works per Jamf/Hexnode admin reports (macOS 13–15), not documented by Apple and untested on 27.x. Tradeoff: silences every Background Items banner, including ones for login items you didn't add. To try: open it, approve in System Settings > General > Device Management, then `sure` (re-registers stubs, normally fires banners); a banner means it failed, so remove it and delete the draft
- [ ] Dedup stale entries in Notification Settings — dry run `scripts/ncprefs-dedup.py` (read-only); 2026-11-28 run: 0 duplicate bundle-ids, 19 stale (app uninstalled: Chrome, Firefox, CleanMyMac, Pages, Numbers…), 2 moved (keep); needs Darren: approve the removals, then back up, drop them from `apps`, `defaults import`, `killall cfprefsd NotificationCenter` (2026-11-28)
- [ ] Audit cleanup — `re` done on this Mac (2026-11-29: one compinit, old `~/.config/.zcompdump` gone, `wrap-up` skill deployed). Needs Darren: `sure` (darwin.nix, nix-daemon and the Dock changed), then `nix store info`; `re` on the iMac, ft and hetzner; optionally `tidy --dry-run` then `tidy` to drop the old Claude Code binaries (2.1.185, 2.1.289). Then set the Status of `.claude/architecture-cleanup-2026-11.md` to done and move it to `.claude/_archive/` (2026-11-29)
- [ ] Obsidian cask: off the Dock (2026-11-29), still installed. Remove `"obsidian"` from `profiles/macos.nix`? Needs Darren: `cleanup = "zap"` also deletes its `~/Library` data (vaults already imported into Logbook)
- [ ] Hetzner still runs `data-monitor.service` (Polymarket monitor, project parked since July; seen 2026-11-29). Needs Darren: keep or stop it. The `rooms-demo` container (public through `tailscale funnel` on 443) and `rooms-staging` (tailnet only, `tailscale serve` on 8443) are deliberate since 2026-11-30: see `~/Documents/42tirana/tasks/2026-11-meeting-room-booking/.claude/todo.md`
- [ ] Apply the 2026-11-30 changes on the work iMac — needs Darren: `re` there (done on the MacBook 2026-11-30: `clasp` alias and `clasp_config_auth` live, `~/.clasprc.json` deleted). On the iMac: the token `~/.config/google/clasprc.json` arrives only if that folder is synced, otherwise `clasp login` once (2026-11-30)
- [ ] Config-driven `backup` — needs Darren: four answers, nothing built. Proposal: one config file (name, source, excludes, destination, frequency, copies kept), a generic folder part that skips when the newest archive is fresh, archives and prunes; Anki and Logbook stay their own parts; a daily launchd run (needs `sure`). Questions: (1) config in its own file [yes] or a table in `backup.sh`; (2) which folders besides `42tirana/tasks` (candidates `42tirana/.claude`, `cursus`, the hub database; not `resources/data`, not pushed repos; `tasks/` is 2.7 GB, 2.3 GB of it the website's dependencies: excludes matter); (3) destination: Dropbox like the others, though the task folders hold student records (misconduct reports); (4) numbers: daily, 7 copies for `tasks` (2026-11-30)
- [ ] VS Code workspace trust — needs Darren: pick one. (1) `security.workspace.trust.startupPrompt: "once"` in `configs/vscode-settings.jsonc` and trust parents by hand per Mac [recommended; he already trusts `~/.config`, `~/Documents/dev`, `42tirana/tasks`, `42tirana/cursus`]; (2) `enabled: false` (nothing restricted, student repos included); (3) write the list into VS Code's state from an activation script (undocumented, advised against). The trusted list is not a setting: `~/.vscode-shared/sharedStorage/state.vscdb`. Student-code side: bocal `.claude/architecture-student-code-safety.md` (2026-11-30)
- [ ] Leftovers of the `tidy` cache wipes (MacBook 2026-11-28, iMac 2026-11-30; `tidy` fixed in `f950931`): ~25 daemons on each Mac still hold deleted `Cache.db` files (harmless, list with `lsof -a -nPl -u $UID +L1`); iCloud already restarted on both. Needs Darren: restart VS Code on the iMac (cpptools lost its `.browse.VC.db`), and reboot both Macs when convenient (2026-11-30)
- [ ] Apply the 2026-12-16 changes on the work iMac — needs Darren: `sure` there (done on the MacBook 2026-12-17). It brings the `ft` alias (42admin commands), `python3` following nixpkgs (3.14 now), the flake inputs of 2026-12-15, the `block-rebuild` hook that also blocks `upgrade`, and it uninstalls Notion (cask parked; `cleanup = "zap"` deletes its data too) (2026-12-17)
- [ ] `upgrade` step 4 (runs the `re` alias when the inputs changed and built, `a7a43cf`) has not run end to end: the first real run (2026-12-16) stopped at the build (obsidian-skills moved its skills, fixed in `72c2f34`) and the lock was then committed by hand (`8c33a33`). On the next `upgrade` that brings new inputs, check it prints "Activating (re)" and lands in a new shell; note the result in `lessons.md` (2026-12-17)
- [ ] Python version — needs Darren: `home.nix` now takes `python3` (the nixpkgs default, 3.14.10 today, moves with `upgrade`); the alternative is pinning `python315` (the campus workstations run 3.15.2; pip and virtualenv for it are cached). Claude picked `python3` on 2026-12-16, never confirmed (2026-12-17)
- [ ] Declare the remaining global keyboard shortcuts (see below)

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

- [ ] recurring task "run backup" (monthly; umbrella over `anki-backup`, `logbook-backup`, tasks/2026-11-setup-cleanup Area G) once Logbook's task CLI is the place for it (2026-11-27)
- [ ] `anki-restore`: decide if a `--profile` flag is worth it (it targets the live profile only; a decompressed backup was verified to open in scratch 2026-11-27); from the anki-setup task, folded in 2026-12-19 — needs Darren (2026-12-19)
