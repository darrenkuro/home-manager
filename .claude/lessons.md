# Lessons Learned

Non-obvious failures hit in this repo. BTM-specific gotchas live in `btm.md`.

## Nix Store mount (darwin-store daemon, `modules/services/nix-daemon/spec.nix`)

- It runs BEFORE /nix is mounted, so its wrapper can't use Nix's bash → `mkWrapper { useSystemBash = true; }` (`/bin/bash`).
- `diskutil apfs unlockVolume` needs BOTH the device (`disk3s7`) AND `-user <crypto user UUID>`; the same UUID is the keychain item name (`security find-generic-password -s`).
- In `diskutil apfs list`, "Nix Store" is on the line AFTER the device id → `awk '/Nix Store/ {print prev} {prev=$0}'`.

## nix-darwin deletes daemons a generation stops declaring

Activation removes every `/Library/LaunchDaemons/org.nixos.*` plist the previous generation declared and the new one doesn't. Once the BTM module has run, nix-darwin owns `org.nixos.darwin-store` (the installer's original is gone) — so gating it off (`enableNixBtm = false` for work) silently deleted the volume-unlock daemon on the work iMac; the next reboot left the encrypted Nix Store locked (/nix empty, every /etc and ~ symlink dangling, shell and sshd dead). **Every macOS profile must declare a darwin-store daemon** (`modules/services/nix-daemon/store-mount.nix` is the stub-free one). Manual recovery: `security find-generic-password -s <volume UUID> -w /Library/Keychains/System.keychain | diskutil apfs unlockVolume <dev> -mountpoint /nix -stdinpassphrase`.

## nix-darwin leaves user agents a generation stops declaring

Unlike daemons, removed `launchd.user.agents` stay loaded with their plists in place (seen removing postgresql). When deleting a service with user agents: after the rebuild, `launchctl bootout gui/$UID/<label>`, `rm` the plist, and remove its stub + `.stub-manifest-<Name>` from `~/.local/share/app-stubs`.

## nix-darwin launchd facts

- nix-darwin passes `ProgramArguments` as-is (no `/bin/sh -c` wrapper, unlike HM's `launchd.agents`) — what makes BTM naming work.
- It never adds `AssociatedBundleIdentifiers`; `mkStubInstall` patches it in.
- `system.primaryUser` is required for `launchd.user.agents`, `system.defaults.dock`, etc.
- GUI apps (Dock/Spotlight) only see env from `launchd.user.envVariables`.

## New user agent whose program is an HM-linked path fails its first load

`sure` loads `launchd.user.agents` _before_ home-manager activates, so a new agent pointing into the HM tree (e.g. `~/.config/claude/skills/42admin/scripts/locations`) finds no program at `RunAtLoad` → launchd `access(X_OK) … errno 2`, exit 78, empty log, job stuck in "could not initialize" (2026-11-02, locations-archive). BTM is _not_ involved (disposition stays `[enabled, allowed, notified]`). Never `kickstart` it — that hangs. Fix: `launchctl bootout gui/$(id -u)/<label>` then `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/<label>.plist`. Only bites the first install; diagnose with `/usr/bin/log show --predicate 'process == "launchd" AND eventMessage CONTAINS "<label>"'`.

## Universal Clipboard: never `killall pboard`

Killing `pboard` mid-transfer wedges the local `useractivityd`: it stops hearing the other Mac's "pboard available" advertisements and stops advertising local copies, while Handoff itself keeps working (2026-11-02, both directions dead for 25 min). Fix: `killall useractivityd` on the broken Mac (it respawns; ~10 s to recover). Diagnose: `/usr/bin/log show --last 30m --predicate 'process == "useractivityd" AND category == "pasteboard-server"'` — healthy shows `Received pboard available advertisement` / `Types Requested from remote`. sharingd's `Unable to decrypt activity level … -6727` is unrelated noise.

It also wedges with no `pboard` kill (2026-12-04): the iMac's `useractivityd`, up since 15 Nov, logged its own copies (`Got type update from client`) but the MacBook never got `Received pboard available advertisement`, while MacBook → iMac and Handoff adverts worked. One direction dead = the daemon on the copying side. `clipreset` (`functions/clipreset.sh`) restarts it on this Mac and on `work` over ssh; a copy 10 s later went through both ways.

## writeTextFile wrappers need `destination = "/bin/${name}"`

`mkStubInstall` expects `${drv}/bin/${name}` (the `writeShellApplication` layout); bare `writeTextFile` outputs to `$out` directly.

## brew bundle cleanup DOES uninstall Mac App Store apps

`sure` runs `brew bundle --zap --force-cleanup`, which uninstalls mas apps missing from `masApps` (Sep 2026: removing 4 entries from `profiles/macos.nix` deleted Pages, Numbers, Trello, OmniFocus). Treat any masApps removal as destructive. Restore = re-add the id and `sure`.

## dprint

- **Nix plugin instability (fixed in dprint-plugin-nix v0.1.1, 2026-10-31):** v0.1.0 dropped commas when wrapping a function arg set `{ a, b, … }:` longer than `lineWidth`, so the output re-parsed as an attrset → "failed when ensuring a stable format" (issue #1; also silently dropped `args@`). `claude.nix` now formats cleanly. `flake.nix` and `lib/launchd-btm.nix` no longer error but stay hand-formatted: indent mismatch and uglier `if`-body / `let … in` layouts respectively (plugin follow-ups, not filed yet).
- **VSCode extension only formats under the discovered config's folder** — it never falls back to `~/.config/dprint/dprint.json` (the CLI does). Hence `dprint.json` lives at the repo ROOT; moving it under `configs/` silently kills format-on-save repo-wide.

## zsh alias-in-alias expansion (why functions use /bin/rm)

zsh re-expands aliases inside alias text AND inside function bodies at source time. At shell startup the functions load before the aliases are defined, so it bites when a file is sourced into a shell that already has them (re-sourcing in a live shell, `zsh -ic 'source <file>'`). With `rm` aliased to trash on mac, any `rm` there then becomes `trash` — so `functions/*.sh` call `/bin/rm` (and `command ls`) explicitly.

## `git checkout -- <file>` reverts ALL uncommitted edits

When undoing a temporary tweak (e.g. a sed-uncommented toggle), stage the file's real changes first or undo with a second sed — checkout reverts to HEAD.

## `re` hangs non-interactively

`re` ends in `exec zsh`; from a script/background shell that becomes an interactive shell idling on a pipe — the switch succeeds but the process never exits. (Moot while rebuilds are manual-only.)

- 2026-11-26: the PostToolUse format hook re-indents `flake.nix` (2-space file vs `indentWidth: 4`) on every Edit/Write — patch `flake.nix` through the shell (sed/python heredoc) instead, then `git diff --stat` must stay small.
- 2026-11-27: `functions/*.sh` are sourced into interactive zsh, so aliases expand inside them at definition time: `ls` → `eza` (`-t` means `--time <FIELD>`), `rm` → `trash`. Use `command ls` and `/bin/rm` (as `tidy` does); test a new function with `zsh -ic 'source <file>; <fn> --dry-run'`, never with bash. Hit by `anki-backup` (`3beddca`).
- 2026-11-28: an SQLite `.backup` copy inherits WAL mode, so any later open leaves `-wal`/`-shm` files beside it (and beside a temp name that is then renamed). Switch the copy to `journal_mode = delete` and remove the then-empty sidecars before checking and renaming (`logbook-backup`, `401ca23`).
- 2026-11-29: the `block-rebuild.sh` hook matches rebuild command text anywhere in a Bash call, including inside a heredoc that only edits docs (README text mentioning a `darwin-rebuild switch`). Write such an edit script to a scratch file and run `python3 <file>`.
- 2026-11-29: a `for … || break` loop does not fail the `&&` chain after it, so a cleanup step at the end of the chain (`git branch -D`) ran although nothing had been applied (bad `git cherry-pick -q` flag). Verify the result before any destructive step; lost branch tips are in `git reflog`.
- 2026-11-29: two logical changes in one file (`home.nix`) end up in one commit with `git add <file>`; commit the first before making the second edit.
- 2026-11-30: `rm` on a file a process holds open only removes its name; macOS SQLite then fails every write (`SQLITE_IOERR_VNODE`) until the process restarts. `tidy` emptying `~/Library/Caches` under a running `cloudd` stalled iCloud sync on both Macs for days. Never delete a cache entry that `lsof` shows open (`tidy` now checks, `f950931`).
- 2026-11-30: `lsof -u <uid> +L1` ORs its filters and also lists healthy files; add `-a` to AND them (`lsof -a -nPl -u $UID +L1`). `-nPl` cuts a full scan from ~5 s to 0.2 s.
- 2026-12-16: the live rebuild alias calls `scripts/bump-own.sh` by its path, and the alias only changes when a rebuild succeeds, so renaming or moving that script breaks the next rebuild. Add a mode to it (`--upstream`) instead of renaming.
- 2026-12-16: commands for hand use go behind an alias, never a folder on PATH (Darren): the 42admin scripts folder would have shadowed `pull`, `view` and `doctor`. One dispatcher alias (`ft <command>`) covers a whole folder.
- 2026-12-16: an upstream skills input can change its layout (obsidian-skills: `skills/` → `plugins/obsidian/skills/`). The path edit and that input's lock bump go in one commit, since neither builds without the other; `bump-own.sh --upstream` builds before it commits, so the lock is restored and nothing is pushed when this happens.
- 2026-12-16: `pip install --user` against a Nix Python leaves launchers in `~/.local/bin` whose shebang points at a store path; once that Python is garbage-collected they fail with "bad interpreter". Use a venv (global rule); 22 such launchers and a 1.2 GB `~/.local/lib/python3.11` were removed.
- 2026-12-17: a first build against a nixpkgs two months newer is nearly all download (19 min on the campus network, nothing compiled). Run it in the background and check `nettop`/`ls -lt /nix/store` before calling it stuck.
- 2026-12-19: dprint (shfmt, bash parser) cannot format `functions/tidy.sh`: `${(@k)xdg_relocated}` is zsh-only. Hand-format edits to match the surrounding code.
- 2026-12-20: `upgrade` step 4 (its own `re`, `a7a43cf`) works end to end, judged from the record: the lock commits `b59c129` (2026-12-17 14:03) and `567ec8a` (2026-12-18 20:09) were each followed within a minute by a new hm generation (506, 507). Nobody watched the "Activating (re)" line or the new shell.
- 2026-12-21: a `let` name beats `with pkgs`, so `let gh = "…/bin/gh"` in `git.nix` turned `home.packages = with pkgs; [ gh ]` into a string and broke `re` ("not of type package"). Name such bindings apart from packages (`ghBin`). Checking one option (`nix eval …xdg.configFile."git/config".text`) did not catch it: before asking for `re`, evaluate the whole build for every machine, `nix eval --raw .#homeConfigurations.<machine>.activationPackage.drvPath` (evaluates, builds nothing).
- 2026-12-21, testing mistake: while testing the work-org push block (`git.nix` `pushInsteadOf` → `readonly://`), an edge case (a remote with an explicit `pushurl`, which `pushInsteadOf` does not rewrite) was run against the real `42pedago/Reloaded_Piscine-Program` and created branch `zz-never` there as pedago42tirana (same commit as `main`, no content). Deleted with one `git push --delete` on Darren's go. Rule: test a block that guards a real remote only against an address that cannot exist (`https://example.invalid/42pedago/x.git` or a local bare repo under the same path prefix), never against the real org.
- 2026-12-23: `_task` leaves its line open; `_done`, `_fail` and `_skip` clear it with `\r\033[K`, `_warn` does not, so a ▲ printed after a `_task` lands on the task's line. Clear the line first (`doctor`'s runner prints `\r\033[K` before a check's block).
- 2026-12-23: in a test, `out=$(_doctor_part)` runs the part in a subshell, so its `_issues` increment is lost and the count reads 0. Redirect the part's output into a file and read it back, then check `_issues` in the same shell.
- 2026-12-23: zsh loses stdout for the rest of the shell when a shell function that ends a pipeline returns 128 or more
  under a redirection (`printf x | f > /dev/null 2>&1` with `f() { …; return 255; }`): every later `print` vanishes,
  so a failing test shows no message. Test stubs standing in for `ssh` return 1, not 255.
- 2026-12-23: `command ls -t <glob>(N) | head -1` with no match runs `ls -t` with no argument, which lists the cwd:
  `anki-backup` and `anki-restore` would pick any file there (fixed `89dacdb`). Collect the glob into an array
  and call `ls` only when it is non-empty. Tests share one sandbox: a test that needs "no backups" sets its own dirs.
- 2026-12-24, zsh background jobs (`doctor` runs its checks at once): a job started where job control is off (any
  subshell, any script) ignores SIGINT, and so does every command it starts, so Ctrl-C left `sleep`, `ssh` and `nix`
  running. `trap - INT` first thing in the job puts the default back; a command started with `&` inside that job
  needs it again (`(trap - INT; "$@") &`).
- 2026-12-24: `trap … EXIT` set inside a zsh function runs when that function returns, after its locals are gone (the
  temp dir name was empty, nothing was removed). Set it in the body of the subshell that owns the locals.
- 2026-12-24: `trap 'exit 130' PIPE` loops forever on "write error: broken pipe": the exit flushes stdout, which raises
  PIPE again. Point stdout at `/dev/null` in the trap before `exit` (`exec > /dev/null 2>&1`). A process only learns
  the pipe closed when it next writes, so `doctor | head -3` still ends after the first check (~2 s), not at once.
- 2026-12-24: a test stub standing in for a hanging command must `exec sleep <n>`: a plain `sleep` inside a function
  is a child the time limit (`_doctor_within`) does not kill.
- 2026-12-24: shellcheck SC2030/SC2031 (a variable set in a `( … )` and read elsewhere) fails `scripts/check.sh`. Set
  it before the subshell (`mktemp`, `local _issues=0` in the runner) and sum into a variable the subshells never
  touch (`_total`).
- 2026-12-24: `scripts/check.sh 2>&1 | grep -v '^  ok' && git commit` commits even when the gate fails (`grep` found
  lines, so the pipeline is true): `a3ea0d1` fixed a shellcheck failure pushed that way. Gate on check.sh's own status
  (`scripts/check.sh > log; rc=$?`).
