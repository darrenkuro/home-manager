# Manual Setup Checklist

Per-machine state that hm cannot (yet) fully manage. Run `doctor` (functions/doctor.sh)
anytime to verify the checkable items. It runs on every machine, with fewer checks on Linux (ft: gh, SSH key, disk,
WakaTime, a pending reboot; hetzner: SSH key and its own health). Its checks run at once and print under four
sections, `hm`, `accounts`, `server`, `machine`; `doctor <section>` runs one, `doctor quick` only the local checks
(no network, under a second), `doctor audit` the slow scans plain `doctor` leaves out (Mac: a push URL to a work
org; plain `doctor` reminds you once the last audit is a month old). Workflow: new manual step discovered → add it
here → add a `doctor` check if verifiable → automate it if possible and move it up.
`doctor` marks each line ● ok, ✗ a problem (counted; it then returns 1) or ▲ can't tell or a hint (not counted).
The hetzner part also lists each non-ok check of the server's status store (`status-get --flags`, dev/server-infra
`scripts/status/`): ✗ when one fails, ▲ when all only warn; nothing until it is installed there.

## Status legend

- **automated** — hm applies it; nothing to do (listed for provenance)
- **checked** — `doctor` verifies it; the fix is manual
- **manual** — not machine-verifiable; do by hand on each new machine

## Items

| Item                                                | Scope        | Status    | Notes                                                                                                                                                                                                                                                         |
| --------------------------------------------------- | ------------ | --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| hm applied and pushed                               | all          | checked   | `doctor`: the repo is clean, pushed and up to date, and the running home-manager generation is the one the repo evaluates to (else `re`); Mac: a hint when commits since the last `sure` touch the system half                                                |
| Window tiling: Fill + Halves (`⌃⌥\`, `⌃⌥←→↑↓`)      | mac          | automated | `modules/system/symbolic-hotkeys.nix` (via `re`)                                                                                                                                                                                                              |
| sudo via Touch ID                                   | mac          | automated | `darwin.nix` pam (via `sure`)                                                                                                                                                                                                                                 |
| Window tiling: Center, Return to Previous, Quarters | mac personal | automated | `modules/system/symbolic-hotkeys.nix` (via `re`) with the other global shortcuts, as they were on 2026-12-21; the work iMac's are not declared                                                                                                                |
| Alfred Powerpack license                            | mac          | checked   | Alfred → Powerpack tab → enter license                                                                                                                                                                                                                        |
| Alfred prefs repo (`darrenkuro/alfred-workflows`)   | mac          | automated | `re` clones it to `~/.config/alfred/Alfred.alfredpreferences` and points Alfred's prefs.json at it (`modules/apps/alfred.nix`; skipped while Alfred runs — quit it first); sync = git inside `tsync` (commit, pull, push on both Macs), doctor warns on drift |
| Claude Code login                                   | mac          | checked   | `claude` → `/login`                                                                                                                                                                                                                                           |
| Claude Code plugins                                 | mac          | automated | `claudePlugins` activation auto-installs missing required plugins (warns on failure)                                                                                                                                                                          |
| GitHub CLI auth                                     | all          | checked   | `gh auth login -h github.com -p https -w` after the first switch: pedago42tirana first, darrenkuro last (stays active; never switch). Working repos are HTTPS through gh (`docs/git-auth.md`)                                                                 |
| SSH key (one per machine, never copied)             | all          | checked   | `~/.ssh/<sshKey>` per `flake.nix` `machines`; `ssh-keygen -t ed25519` (README). Register the .pub at: GitHub **Authentication** + **Signing** key; personal only: hetzner `deploy` authorized_keys, 42 intra (ft)                                             |
| WakaTime API key                                    | all          | checked   | secret, never in repo; `printf '[settings]\napi_key = <key>\n' > $WAKATIME_HOME/.wakatime.cfg` — key at <https://wakatime.com/api-key>                                                                                                                        |
| Brave Sync chain + categories                       | mac          | checked   | `brave://settings/braveSync/setup` → join chain, enable "Sync everything"; per browser profile, except "personal", which may stay off. `doctor` reads each profile's `Preferences`                                                                            |
| Touch ID enrollment                                 | mac          | checked   | System Settings → Touch ID; fingerprints live in the Secure Enclave, never sync. `doctor`: `bioutil -c`                                                                                                                                                       |
| App logins (Slack, Notion, iCloud, Dropbox, …)      | per profile  | checked   | per-site sessions never sync. `doctor` checks Slack (workspaces), Dropbox (linked, running), each where installed; not iCloud: the Apple Account is signed in first on every Mac                                                                              |
| App Management permission for terminal              | mac          | manual    | System Settings → Privacy & Security                                                                                                                                                                                                                          |
| Nix + nix-darwin bootstrap                          | all          | manual    | first-install command in CLAUDE.md (`#mac` / `#mac-work`)                                                                                                                                                                                                     |
| Homebrew install                                    | mac          | manual    | <https://brew.sh> — required before first `sure`                                                                                                                                                                                                              |
| Apple Development cert in keychain                  | mac personal | manual    | needed by BTM codesigning (`scripts/btm-patch-nix.sh`)                                                                                                                                                                                                        |
