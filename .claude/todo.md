# TODO

- [ ] BTM on the work iMac (named Login Items) — plan + risks in `.claude/architecture-btm-work.md`; boot-critical (Nix store mount daemon), needs a signing-cert decision first
- [ ] Suppress BTM "App Background Activity" notifications — TABLED by Darren 2026-11-29. Draft profile `configs/btm-notifications.mobileconfig` (`com.apple.notificationsettings` → `com.apple.btmnotificationagent` off) lints OK; Apple's spec allows manual install on macOS; it works per Jamf/Hexnode admin reports (macOS 13–15), not documented by Apple and untested on 27.x. Tradeoff: silences every Background Items banner, including ones for login items you didn't add. To try: open it, approve in System Settings > General > Device Management, then `sure` (re-registers stubs, normally fires banners); a banner means it failed, so remove it and delete the draft
- [ ] Dedup stale entries in Notification Settings — dry run `scripts/ncprefs-dedup.py` (read-only); 2026-11-28 run: 0 duplicate bundle-ids, 19 stale (app uninstalled: Chrome, Firefox, CleanMyMac, Pages, Numbers…), 2 moved (keep); needs Darren: approve the removals, then back up, drop them from `apps`, `defaults import`, `killall cfprefsd NotificationCenter` (2026-11-28)
- [ ] Audit cleanup — `re` done on this Mac (2026-11-29: one compinit, old `~/.config/.zcompdump` gone, `wrap-up` skill deployed). Needs Darren: `sure` (darwin.nix, nix-daemon and the Dock changed), then `nix store info`; `re` on the iMac, ft and hetzner; optionally `tidy --dry-run` then `tidy` to drop the old Claude Code binaries (2.1.185, 2.1.289). Then set the Status of `.claude/architecture-cleanup-2026-11.md` to done and move it to `.claude/_archive/` (2026-11-29)
- [ ] Obsidian cask: off the Dock (2026-11-29), still installed. Remove `"obsidian"` from `profiles/macos.nix`? Needs Darren: `cleanup = "zap"` also deletes its `~/Library` data (vaults already imported into Logbook)
- [ ] Hetzner still runs `data-monitor.service` (Polymarket monitor, project parked since July) and Docker container `rooms-demo-demo-1` (seen 2026-11-29). Needs Darren: keep or stop each
- [ ] Leftovers of the `tidy` cache wipes (MacBook 2026-11-28, iMac 2026-11-30; `tidy` fixed in `f950931`): ~25 daemons on each Mac still hold deleted `Cache.db` files (harmless, list with `lsof -a -nPl -u $UID +L1`); iCloud already restarted on both. Needs Darren: restart VS Code on the iMac (cpptools lost its `.browse.VC.db`), and reboot both Macs when convenient (2026-11-30)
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

Decided 2026-11-27 (tasks/2026-11-anki-setup): Anki stays out of hm except two shell functions, `anki-backup` (run by
hand) and `anki-restore`. The 2026-06-18 copy-in-place add-on draft is superseded (hm `programs.anki` and nixpkgs add-ons
lock the Add-ons dialog and fight Anki's updater; note types live in logbook/anki/models, pushed by `logbook sync anki --models`).

- [ ] recurring task "run backup" (monthly; umbrella over `anki-backup`, `logbook-backup`, tasks/2026-11-setup-cleanup Area G) once Logbook's task CLI is the place for it (2026-11-27)
