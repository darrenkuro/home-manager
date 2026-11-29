# hm audit and cleanup plan (2026-11-29)

Status: phases 0–6 executed 2026-11-29 on `main` (Phase 5 pushed straight to main on Darren's go-ahead, no PRs); Phase 7 needs Darren to run `re`/`sure` and the dry runs. Audited at HEAD `33e53f1`.

This file is both the issue record and the execution plan. It is written so that a model with no
other context can execute it one step at a time. Read "Rules for the executor" before touching
anything.

## Baseline at audit time

- All six outputs evaluate: `homeConfigurations.{mac,mac-work,ft,hetzner}` and
  `darwinConfigurations.{mac,mac-work}`.
- `deadnix` reports nothing. `dprint check` fails only on the three known zsh files
  (`functions/tidy.sh`, `functions/noise.sh`, `scripts/nix-prepend-path.sh`).
- `zsh -n` passes on every `functions/*.sh`; `bash -n` passes on `scripts/*.sh` and `travel.sh`.
- `statix` reports only "repeated key" and "empty pattern" style warnings. They are not issues
  and are out of scope: do not restructure attrsets to silence them.
- Not tested: nothing was rebuilt, and no function was executed. Every fix below is unproven
  until its verification passes.

## Claude Code: how it is managed, and why `upgrade` skips it

- It is not brew-managed on purpose. Commit `50ad8ac` (2026-06-12) dropped the `claude-code`
  cask because `homebrew.onActivation.upgrade = false` in `darwin.nix` meant the cask never
  moved, and the cask broke Claude's own updater. The `claude` cask in `profiles/macos.nix` is
  the desktop app, a different product.
- It is installed by the native installer. `home.activation.claudeInstall` in
  `modules/apps/claude.nix` runs `curl -fsSL https://claude.ai/install.sh | bash` once, only if
  `~/.local/bin/claude` is missing. The binary lives in `~/.local/share/claude/versions/<ver>`
  and `~/.local/bin/claude` is a symlink to the current one. Nix never touches it again.
- Auto-update is switched off by hm. Commit `5881084` (2026-06-19) merges
  `env.DISABLE_AUTOUPDATER=1` into `~/.config/claude/settings.json` on every activation, because
  background updates of the 215 MB binary failed on flaky connections. The only update path
  left is running `claude update` by hand.
- `functions/upgrade.sh` runs `brew update`, `brew upgrade` and a flake-age reminder. It never
  calls `claude update`. That is the whole reason `upgrade` does not update Claude Code.
- Side effect: old binaries are never pruned. `~/.local/share/claude/versions` holds four
  versions (997 MB); `2.1.183` and `2.1.185` date from June.

Decision taken in this plan (Phase 1): keep the native install and make `upgrade` call
`claude update`. Going back to the `claude-code` cask is the alternative; it is not recommended
because the cask trails the native channel (2.1.326 vs 2.1.332 on audit day) and would bring
back the updater conflict that `50ad8ac` removed.

## Rules for the executor

1. Read `~/.config/home-manager/CLAUDE.md` first. Its rules win over this file.
2. Never run `re`, `sure`, `home-manager switch`, `darwin-rebuild` or `nix flake update`. A hook
   blocks them. When a step says "ask Darren to run `! re`", stop and ask.
3. Never run the shell functions you are editing unless the step gives the exact safe command
   (a `--dry-run`, or a plan-only call). Several of them delete files.
4. Line numbers in this file are from HEAD `33e53f1` and drift as you edit. Locate every change
   by the quoted text, never by line number alone.
5. Before each step, run its "Precheck". If the precheck does not show what the step describes,
   the issue is already fixed or the audit was wrong: skip the step and write one line about it
   under "Execution log" at the bottom of this file.
6. One step is one commit, in the house format (`git-commit` skill), staged with
   `git add <the files you changed>` only. Never `git add -A`. Run `dprint fmt <changed files>`
   first, except for the three known zsh files, which you hand-format.
7. Phases 1 to 4 and 6 commit directly to `main` and push. Phase 5 steps are refactors: one
   short-lived branch and one PR per step, based on `main`, and show Darren the PR title, body
   and diff before pushing.
8. Do not delete parked code: commented-out imports and casks, `modules/services/polymarket`,
   any function file with `INSTALL_TAG=()`.
9. After every step that edits a `.nix` file, run the eval gate:

   ```bash
   cd ~/.config/home-manager
   for t in mac mac-work ft hetzner; do
       nix eval --raw .#homeConfigurations.$t.activationPackage.drvPath > /dev/null && echo "ok $t"
   done
   for t in mac mac-work; do
       nix eval --raw .#darwinConfigurations.$t.system.drvPath > /dev/null && echo "ok darwin $t"
   done
   ```

   All six lines must print `ok`. New files must be `git add`ed before the eval sees them.
10. After every step that edits a shell file, run `zsh -n <file>` for `functions/*.sh` and
    `bash -n <file>` for `scripts/*.sh`, `travel.sh` and `configs/tmux-nix.sh`. Both must be
    silent.
11. If a verification fails and you cannot see why within two attempts, revert the step with
    `git checkout -- <files>`, log it, and move to the next step.

## Issues, ranked

Confidence column: `C` = confirmed by hand against the code in the audit session, `R` = an
audit agent ran a command that showed it, `I` = inferred from reading only. Treat `I` items
with more suspicion in the precheck.

### High — data safety and security

| ID | Where                                 | Defect                                                                                                                                                                                    | Conf |
| -- | ------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| H1 | `functions/anki-restore.sh`           | `zstd_cmd="nix run nixpkgs#zstd --"` is run unquoted; zsh does not word-split, so it fails. This is the live path (zstd is not on PATH) and it runs after the collection was moved away.  | C    |
| H2 | `travel.sh`                           | Session mode uses the predictable `/tmp/dktravel-$(id -u)`, created with `mkdir -p` and prepended to PATH with no ownership check. On a shared box another user can plant binaries there. | C    |
| H3 | `functions/clean.sh`                  | The "ft fallback" is gated on `command -v tidy`, not on the machine, so it also runs on hetzner and on a Mac without brew, and deletes `~/.cache`, `~/.docker`, `~/.npm` outright.        | C    |
| H4 | `functions/anki-backup.sh`            | `cp` and `rsync` results are unchecked, so `backup` prints "ok" after a failed copy. `rsync --delete` from an empty source media dir would empty the Dropbox mirror.                      | C    |
| H5 | `functions/anki-restore.sh`           | The default-backup lookup uses two globs in one `ls`; when either location has no backups zsh aborts with "no matches found" and nothing is restored.                                     | R    |
| H6 | `functions/{tidy,archive,upgrade}.sh` | Unknown flags are ignored, so a typo such as `tidy --dryrun` runs the destructive path.                                                                                                   | I    |
| H7 | `scripts/bump-own.sh`                 | No branch guard: `re` on a side branch rebases it onto `origin/main` and commits the lock bump there.                                                                                     | I    |
| H8 | `functions/git-init.sh`               | No step is checked; a failed license fetch, `gh repo create` or push still ends in "initialized and pushed".                                                                              | I    |

### Medium — wrong behavior

| ID  | Where                                 | Defect                                                                                                                                                      | Conf |
| --- | ------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| M1  | `functions/upgrade.sh`                | Never updates Claude Code (see section above); old versions are never pruned.                                                                               | C    |
| M2  | `functions/upgrade.sh`                | "inputs last updated N days ago" reads `flake.lock` mtime, which `bump-own.sh` resets on almost every `re`. It showed about 1 day for a 33-day-old nixpkgs. | R    |
| M3  | `scripts/hygiene.sh`, `home.nix`      | `compinit` runs twice per shell, and the XDG dump path `~/.cache/zsh/` does not exist, so the dump still lands in `~/.config/.zcompdump`.                   | C    |
| M4  | `configs/nvim/init.lua`               | Visual-mode `<C-c>` maps to `gcc`, which comments the selection and leaves a pending `c` operator that eats the next motion.                                | R    |
| M5  | `modules/apps/mdserve/mdserve.mjs`    | When the port is busy, the retry keeps the earlier `listening` callback: two URLs printed, two tabs opened, one on the foreign process's port.              | R    |
| M6  | `.claude/btm.md`                      | The new-service template imports `lib/launchd-btm.nix` without the required `homeDir` argument; a service copied from it fails evaluation.                  | I    |
| M7  | `functions/pronounce.sh`              | Non-ASCII words collapse to underscores, so two Japanese words of equal length share one media filename and overwrite each other.                           | R    |
| M8  | `functions/run.sh`, `travel.sh`       | The compile result is unchecked; after a compile error a stale `./a.out` runs and is then deleted.                                                          | I    |
| M9  | `scripts/btm-patch-nix.sh`            | A third-party agent plist is parked as `*.btm-regroup` for up to 120 s with no trap; Ctrl-C leaves it parked for good.                                      | I    |
| M10 | `functions/{upgrade,tidy,archive}.sh` | `cmd && _done …` prints nothing when `cmd` fails, and the run still ends in "complete".                                                                     | I    |
| M11 | `modules/apps/netusage/netusage.py`   | The interval is parsed as a float but passed to `nettop` as `int`, while rates divide by the float: `2.5` gives wrong rates, `0.5` becomes 0.               | I    |
| M12 | `configs/tmux-nix.sh`                 | `NIXROOT` default carries literal quote characters, so the already-in-tmux branch passes a path that does not exist.                                        | R    |
| M13 | `modules/system/aliases.nix`          | `spending` alias runs `$DEV/finance/serve.py`; `~/Documents/dev/finance` no longer exists.                                                                  | C    |
| M14 | `modules/system/aliases.nix`          | `sure` gates `btm-patch-nix.sh` on `profile == "personal"` while `darwin.nix` gates the stubs on `enableNixBtm`. Two sources of truth.                      | I    |
| M15 | `README.md`                           | The `mac-work` section says it keeps Notion and excludes App Store apps and toolchains; the code does the opposite. It also calls the machine key `name`.   | R    |
| M16 | `docs/manual-setup.md`                | "App Management permission … checked (activation warns)" describes a check that does not exist.                                                             | R    |

### Low — dead code, duplication, stale text

| ID  | Where                                         | Defect                                                                                                                                                                                                           | Conf |
| --- | --------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| L1  | `modules/apps/starship.nix`                   | The `~/.config/starship.toml` symlink is never read (`STARSHIP_CONFIG` points at `$HM/configs/starship.toml`).                                                                                                   | R    |
| L2  | `modules/apps/claude.nix`                     | "Remove old hm symlink if present" shim from June, plus a `chmod u+w` that only mattered for a store copy.                                                                                                       | R    |
| L3  | `home.nix`, `darwin.nix`                      | Dead `~/.local/state/sessions` dir and a comment naming the removed `ZSH_SESSION_DIR`.                                                                                                                           | R    |
| L4  | `flake.nix`                                   | `system` is passed in `specialArgs` but no module takes it.                                                                                                                                                      | R    |
| L5  | `lib/launchd-btm.nix`                         | `excludeShellChecks` parameter has no caller.                                                                                                                                                                    | R    |
| L6  | `modules/apps/git.nix`                        | `git` is installed twice (`home.packages` and `programs.git.enable`).                                                                                                                                            | R    |
| L7  | `darwin.nix`                                  | `brews = [ ];` equals the option default.                                                                                                                                                                        | R    |
| L8  | `modules/system/env.nix`                      | `HISTFILE` duplicates `programs.bash.historyFile`; `$HOME/Library/pnpm` is put on PATH on Linux too.                                                                                                             | R    |
| L9  | `modules/services/nix-daemon/darwin.nix`      | Six `serviceConfig` values re-declare nix-darwin's own defaults; only `ProgramArguments` and `RunAtLoad` differ.                                                                                                 | R    |
| L10 | `modules/apps/claude.nix`                     | `hmManagedPlugins` is a hand-kept union of `skillPlugins` and `commandPlugins`; the settings path is spelled two ways.                                                                                           | I    |
| L11 | `modules/apps/drill.nix`                      | `drill` passes `--experimental-strip-types`, `logbook` does not; Node 22.23 strips by default.                                                                                                                   | R    |
| L12 | `home.nix`                                    | Two consecutive `lib.optionals isMac [...]` import lists.                                                                                                                                                        | I    |
| L13 | `scripts/copy-files.sh`, `home.nix`           | `envsubst` substitutes nothing in the three copied configs, yet `gettext` is installed for it.                                                                                                                   | R    |
| L14 | `configs/tmux.conf`                           | About 30 of 52 lines are someone else's commented-out bindings; `pane-base-index 1` is set twice.                                                                                                                | R    |
| L15 | `configs/starship.toml`                       | `$git_metrics` never renders (module disabled, no section); `[nodejs]` is styled while disabled.                                                                                                                 | R    |
| L16 | `configs/vscode-settings.jsonc`               | Empty `"[python]": {}` and `material-icon-theme.files.associations: {}`.                                                                                                                                         | I    |
| L17 | `functions/*.sh`                              | The Dropbox backup root is spelled out four times, the Anki profile path twice; `_tsync_warn` is a generic helper living in `tsync`.                                                                             | R    |
| L18 | `modules/apps/netusage/netusage.py`           | `render()` re-implements `_panel_lines()` with a PID column; the docstring is wrong for dual mode.                                                                                                               | I    |
| L19 | `modules/apps/mdserve/*`                      | `--port` parsed twice and unvalidated; `name` always equals `slug`; unreachable "older server" fallback; stale "single file" header; `?p=` images with spaces 404; search snippet offsets shift on case-folding. | R    |
| L20 | comments in several files                     | Stale text: see Phase 6 step list.                                                                                                                                                                               | I    |
| L21 | `README.md`, `CLAUDE.md`, `docs/`, `.claude/` | The same content is kept in two or three docs (first-install command, targets, config strategies, toggles, dprint failures).                                                                                     | I    |

### Needs Darren's decision — do not execute without an answer

| ID | Question                                                                                                                                               |
| -- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| D1 | `functions/pronounce.sh` (M7): nothing references it and the anki skill now does TTS. Park it with `INSTALL_TAG=()`, or keep it and fix the filename?  |
| D2 | `modules/apps/alfred.nix` `oldDir` move shim: can it go? Only after the work iMac has run `re` since 2026-11-12.                                       |
| D3 | hetzner carries aliases for tools it lacks (`hx`, `tokei`, `xclip`) and files such as `.clang-format`. Gate them on `!isServer`, or leave as harmless? |
| D4 | `ccd` and `clauded` are identical aliases in `claude.nix`. Drop one?                                                                                   |
| D5 | `home.nix` installs `flake8` only for `python.linting.*` settings that the VS Code Python extension may have removed. Drop both?                       |
| D6 | `configs/btm-notifications.mobileconfig` is an unconsumed draft tracked in `todo.md`. Leave it in `configs/` until wired?                              |
| D7 | `rustc` sits in the mac-only package list while `cargo` is in the all-non-server list. Move it up, or delete it?                                       |

## Phase 0 — baseline

1. `cd ~/.config/home-manager && git status --short` must be empty and
   `git branch --show-current` must print `main`. If not, stop and ask.
2. Run the eval gate (rule 9). All six must print `ok`.
3. Save the baseline for the "must not change" checks in Phases 4 and 5:

   ```bash
   mkdir -p /tmp/hm-baseline && cd ~/.config/home-manager
   for t in mac mac-work ft hetzner; do
       nix eval --raw .#homeConfigurations.$t.activationPackage.drvPath > /tmp/hm-baseline/hm-$t
   done
   nix eval --json .#darwinConfigurations.mac.config.launchd.daemons.nix-daemon.serviceConfig \
       > /tmp/hm-baseline/nix-daemon.json
   ```

## Phase 1 — Claude Code updates (M1)

### Step 1.1 — `upgrade` calls `claude update`

- File: `functions/upgrade.sh`.
- Precheck: `grep -c 'claude' functions/upgrade.sh` prints `0`.
- Change: insert a new section between the Homebrew section and the "Nix flake inputs"
  section, in the style of the surrounding code:

  ```zsh
  # ─────────────────────────────────────────────────────────────────────────
  # 2. Claude Code — native install with its auto-updater disabled by hm
  #    (modules/apps/claude.nix), so this is the only place it gets updated.
  # ─────────────────────────────────────────────────────────────────────────
  _header "Claude Code"

  if ! command -v claude > /dev/null 2>&1; then
      _skip "claude not installed"
  elif $dry_run; then
      _item "installed: $(claude --version)"
      _item "would run: claude update"
  else
      claude update
  fi
  ```

  Renumber the Nix section's comment from `2.` to `3.`. In the header comment at the top of the
  file, change "brew update + upgrade, plus a report-only Nix inputs reminder" to also name
  `claude update`.
- Verify: `zsh -n functions/upgrade.sh`. Then ask Darren to run `! re`, open a new shell and
  run `upgrade --dry-run`; the output must contain a "Claude Code" header and
  "would run: claude update", and must not download anything.
- Commit: `feat(upgrade): update Claude Code`.

### Step 1.2 — `tidy` prunes old Claude Code binaries

- File: `functions/tidy.sh`.
- Precheck: `ls ~/.local/share/claude/versions | wc -l` prints more than `1`, and
  `grep -c 'share/claude/versions' functions/tidy.sh` prints `0`.
- Read the whole file first and copy the pattern of an existing step that deletes files and
  honors the dry-run flag. Add one step that:
  1. resolves the live binary: `local live; live=$(readlink "$HOME/.local/bin/claude")`;
  2. returns without deleting anything if `$live` is empty or is not a file;
  3. for every file in `~/.local/share/claude/versions/` whose path is not `$live`, deletes it
     with `/bin/rm -f` (in dry-run, only lists it).
- Verify: `zsh -n functions/tidy.sh`. After Darren runs `! re`: `tidy --dry-run` lists the old
  versions and not the live one, and `ls ~/.local/share/claude/versions | wc -l` is unchanged
  after the dry run.
- Commit: `feat(tidy): prune old Claude Code binaries`.

### Step 1.3 — document it

- File: `modules/apps/claude.nix`. In the comment above `home.activation.claudeSettings`,
  replace "update manually via `claude update`" with "updated by `upgrade`
  (functions/upgrade.sh), which runs `claude update`".
- File: `CLAUDE.md`, "Claude Code Config" list: add one bullet: "binary — native installer,
  outside Nix and outside brew (`claudeInstall` bootstraps it once); auto-update is off, so
  `upgrade` runs `claude update` and `tidy` prunes old versions".
- Verify: eval gate.
- Commit: `docs(claude): say who updates the binary`.

## Phase 2 — data safety and security (H1 to H8)

### Step 2.1 — `anki-restore`: zstd fallback and glob lookup (H1, H5)

- File: `functions/anki-restore.sh`.
- Precheck: `grep -n 'zstd_cmd' functions/anki-restore.sh` shows a string assignment and an
  unquoted `$zstd_cmd`.
- Changes:
  1. Replace the two lines

     ```zsh
     local zstd_cmd="zstd"
     command -v zstd >/dev/null 2>&1 || zstd_cmd="nix run nixpkgs#zstd --"
     ```

     with

     ```zsh
     local -a zstd_cmd=(zstd)
     command -v zstd > /dev/null 2>&1 || zstd_cmd=(nix run nixpkgs#zstd --)
     ```
  2. Replace `| $zstd_cmd -d -q -o` with `| "${zstd_cmd[@]}" -d -q -o` and delete the
     `# shellcheck disable=SC2086` line above it.
  3. In the `command ls -t "$mirror"/backup-*.colpkg "$profile"/backups/backup-*.colpkg` line,
     append `(N)` to each of the two globs: `backup-*.colpkg(N)`.
  4. Directly before the `mkdir -p "$safety"` line, add a check that the decompressor works
     before anything is moved:

     ```zsh
     "${zstd_cmd[@]}" --version > /dev/null 2>&1 || {
         echo "anki-restore: zstd is not runnable; nothing was changed" >&2
         return 1
     }
     ```
- Verify: `zsh -n functions/anki-restore.sh`, and this probe must print `ok`:
  `zsh -c 'local -a c=(echo ok --); "${c[@]}" | cut -d" " -f1'`.
  Do not run `anki-restore --go`.
- Commit: `fix(anki-restore): array for the zstd fallback, null globs`.

### Step 2.2 — `travel.sh`: own the temp dir (H2)

- File: `travel.sh`.
- Precheck: `grep -n '_DK_DIR="/tmp/dktravel' travel.sh` matches one line.
- Change: replace the line `mkdir -p "$_DK_DIR" "$_DK_BIN"` with

  ```sh
  mkdir -p -m 700 "$_DK_DIR" && mkdir -p "$_DK_BIN"
  if [ ! -O "$_DK_DIR" ]; then
      echo "travel.sh: $_DK_DIR is not owned by you; refusing to use it" >&2
      return 1 2> /dev/null || exit 1
  fi
  ```

  The file is sourced, which is why it uses `return` with an `exit` fallback.
- Verify: `bash -n travel.sh && zsh -n travel.sh`.
- Commit: `fix(travel): refuse a temp dir owned by someone else`.

### Step 2.3 — `clean`: gate the fallback on the ft machine (H3)

- File: `functions/clean.sh`.
- Precheck: the file contains `# ── ft fallback` and no `HM_NAME`.
- Change: directly after the `if command -v tidy … fi` block, add

  ```zsh
  if [ "${HM_NAME:-}" != FT ]; then
      echo "clean: tidy is unavailable here and the minimal scrub is ft-only" >&2
      return 1
  fi
  ```
- Verify: `zsh -n functions/clean.sh`; `git grep -n 'HM_NAME' modules/system/env.nix` shows the
  variable is exported uppercased.
- Commit: `fix(clean): run the minimal scrub on ft only`.

### Step 2.4 — `anki-backup`: check the copies (H4)

- File: `functions/anki-backup.sh`.
- Precheck: `grep -n 'cp -p "\$newest"' functions/anki-backup.sh` shows a line with no `||`.
- Changes: `cp -p "$newest" "$dst/"` becomes `cp -p "$newest" "$dst/" || return 1`. Before the
  `rsync -a --delete` line add

  ```zsh
  if [ -z "$(command ls -A "$src/collection.media" 2> /dev/null)" ]; then
      echo "anki-backup: $src/collection.media is empty; refusing to mirror deletions" >&2
      return 1
  fi
  ```

  and append `|| return 1` to the `rsync` line. Append `(N)` to the `backup-*.colpkg` glob on
  the `newest=` line near the top if it has none.
- Verify: `zsh -n functions/anki-backup.sh`; then `zsh -ic 'anki-backup --dry-run'` prints its
  plan and changes nothing.
- Commit: `fix(anki-backup): fail on a failed copy, never mirror an empty media dir`.

### Step 2.5 — reject unknown flags (H6)

- Files: `functions/tidy.sh`, `functions/archive.sh`, `functions/upgrade.sh`.
- Precheck: `git grep -n -A6 'case "\$arg"' functions/tidy.sh functions/archive.sh` shows no
  `*)` branch.
- Change: in the `case` of `tidy` and `archive`, add a last branch
  `*) echo "<name>: unknown option: $arg" >&2; return 2 ;;` with the function's name. In
  `upgrade`, replace the single `[[ "${1:-}" == … ]] && dry_run=true` line with

  ```zsh
  case "${1:-}" in
      "") ;;
      --dry-run | -n) dry_run=true ;;
      *)
          echo "upgrade: unknown option: $1" >&2
          return 2
          ;;
  esac
  ```
- Verify: `zsh -n` on the three files. After `! re`: `tidy --dryrun; echo $?` prints the error
  and `2`.
- Commit: `fix(functions): reject unknown options instead of running for real`.

### Step 2.6 — `bump-own.sh`: main only (H7)

- File: `scripts/bump-own.sh`.
- Precheck: `grep -c -E 'symbolic-ref|rev-parse --abbrev' scripts/bump-own.sh` prints `0`.
- Change: read the file; it defines a `g` helper for git and a `warn` helper. After those
  definitions and before the first `g pull`, add

  ```bash
  if [ "$(g symbolic-ref --short -q HEAD)" != main ]; then
      warn "not on main; skipping the pull and the input bump"
      exit 0
  fi
  ```

  If `warn` does not exist under that name, use the script's own message helper.
- Verify: `bash -n scripts/bump-own.sh && shellcheck scripts/bump-own.sh`.
- Commit: `fix(bump-own): skip on any branch but main`.

### Step 2.7 — `git-init`: stop at the first failure (H8)

- File: `functions/git-init.sh`.
- Change: append `|| return 1` to each command between the license fetch and the final success
  message (license fetch, `git init`, `git add`, `git commit`, `gh repo create`, `git push`).
  Do not change their arguments.
- Verify: `zsh -n functions/git-init.sh`. Do not run it.
- Commit: `fix(git-init): stop at the first failed step`.

## Phase 3 — wrong behavior (M2 to M16)

### Step 3.1 — a `_fail` helper, and use it (M10)

- Files: `functions/_ui.sh`, then `functions/upgrade.sh`, `functions/tidy.sh`,
  `functions/archive.sh`.
- Precheck: `git grep -n '&& _done' functions/` lists the call sites.
- Change: in `_ui.sh`, add `_fail` next to `_done`, same shape, with a red `✗`. Use the color
  variables already defined there; add `_C_RED` only if it is missing. Then rewrite each
  `cmd && _done "X"` listed by the precheck as

  ```zsh
  if cmd; then _done "X"; else _fail "X failed"; fi
  ```

  In `upgrade.sh`, `brew upgrade --quiet` followed by an unconditional `_done "Packages upgraded"`
  gets the same treatment. Update the first comment line of `_ui.sh` to say it is shared by all
  `functions/*.sh`.
- Verify: `zsh -n` on the four files; `git grep -n '&& _done' functions/` prints nothing.
- Commit: `fix(functions): report failed steps instead of going silent`.

### Step 3.2 — flake age from the lock, not the mtime (M2)

- File: `functions/upgrade.sh`.
- Precheck: `grep -n 'stat -f %m "\$lock"' functions/upgrade.sh` matches.
- Change: replace the `age_days=` line with

  ```zsh
  age_days=$((($(date +%s) - $(jq -r '.nodes.nixpkgs.locked.lastModified' "$lock")) / 86400))
  ```

  change the printed text from "inputs last updated" to "nixpkgs is", and add `jq` to
  `REQUIRED_TOOLS`.
- Verify: `zsh -n functions/upgrade.sh`;
  `jq -r '.nodes.nixpkgs.locked.lastModified | todate' flake.lock` prints a date.
- Commit: `fix(upgrade): measure input age from the lock`.

### Step 3.3 — one `compinit`, in the XDG cache (M3)

- Files: `home.nix`, `scripts/hygiene.sh`.
- Precheck: `grep -c compinit ~/.config/.zshrc` prints `3`, and
  `git grep -n 'hygiene.sh'` shows one reference in `home.nix` (plus docs).
- Change: delete `scripts/hygiene.sh` with `git rm`, delete the `home.nix` line that sources it,
  and inside the existing `programs.zsh = { … }` block add

  ```nix
  # Completion dump in the XDG cache; the mkdir matters because `tidy` clears ~/.cache
  completionInit = ''
      autoload -Uz compinit && mkdir -p "$XDG_CACHE_HOME/zsh" && compinit -d "$XDG_CACHE_HOME/zsh/zcompdump"
  '';
  ```

  Remove any other mention of `hygiene.sh` that `git grep hygiene` still shows.
- Verify: eval gate; `git grep -n hygiene` prints nothing. After `! re` and a new shell:
  `grep -c compinit ~/.config/.zshrc` prints `1` and `ls ~/.cache/zsh/zcompdump` exists.
  Then `rm ~/.config/.zcompdump` is safe for Darren to run.
- Commit: `fix(zsh): single compinit with an XDG dump`.

### Step 3.4 — nvim comment mappings (M4)

- File: `configs/nvim/init.lua`.
- Precheck: `grep -n '<C-c>' configs/nvim/init.lua` shows a mapping whose right-hand side is
  `gcc` for mode `x` (or for a mode table that includes `"x"`).
- Change: normal mode keeps `gcc`; visual mode (`"x"`) must map to `gc`. Do this for both
  `<leader>c` and `<C-c>`, keeping the existing options table (it needs `remap = true`), so
  that there are exactly four mappings: `n`→`gcc` and `x`→`gc` for each key.
- Verify:
  `nvim --headless -i NONE -n -u configs/nvim/init.lua -c 'lua print(vim.fn.maparg("<C-c>","x"))' -c qa 2>&1 | tail -1`
  prints `gc`. If plugin loading makes that command error, ask Darren to check `:xmap <C-c>`
  after `! re`.
- Commit: `fix(nvim): visual-mode comment toggle uses gc`.

### Step 3.5 — mdserve: one listening callback (M5)

- File: `modules/apps/mdserve/mdserve.mjs`.
- Precheck: read the block near the end that calls `server.listen(port, host, callback)` and
  retries on `EADDRINUSE`.
- Change: move the body of that callback into one `server.on('listening', () => { … })`
  registered once, outside the retry function, reading the port from `server.address().port`.
  Every `server.listen(...)` call then takes only the port and the host.
- Verify: `node --check modules/apps/mdserve/mdserve.mjs`. After `! re`, Darren runs
  `nc -l 8383 &` then `mdserve <some.md> --no-open`: exactly one URL is printed.
- Commit: `fix(mdserve): one listening handler across port retries`.

### Step 3.6 — the small ones

One commit each, in this order.

| Step | Issue | File                                | Change                                                                                                                                                                                                          | Verify                                                                         |
| ---- | ----- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| 3.6a | M6    | `.claude/btm.md`                    | In the template, `{ lib, pkgs, ... }:` becomes `{ lib, pkgs, homeDir, ... }:` and `{ inherit lib pkgs; }` becomes `{ inherit lib pkgs homeDir; }`.                                                              | `git grep -n 'launchd-btm.nix {'` shows `homeDir` in all.                      |
| 3.6b | M8    | `functions/run.sh`, `travel.sh`     | Append `\|\| return` to each compile command (`cc`, `c++`, `gcc`…) in the `run` function of both files.                                                                                                         | `zsh -n functions/run.sh && bash -n travel.sh`.                                |
| 3.6c | M9    | `scripts/btm-patch-nix.sh`          | In `reregister_agent`, right after the plist is moved to `$parked`, add `trap 'mv "$parked" "$plist" 2>/dev/null' EXIT INT`; after it is moved back, `trap - EXIT INT`.                                         | `bash -n` and `shellcheck` on the file.                                        |
| 3.6d | M11   | `modules/apps/netusage/netusage.py` | Parse the interval with `int(...)`, exit with a usage message if it is below 1, and drop the `str(int(interval))` conversion in favor of `str(interval)`.                                                       | `python3 -m py_compile` with `PYTHONPYCACHEPREFIX=$(mktemp -d)`.               |
| 3.6e | M12   | `configs/tmux-nix.sh`               | `NIXROOT="${NIXROOT:-\"$HOME/sgoinfre/nix\"}"` becomes `NIXROOT="${NIXROOT:-$HOME/sgoinfre/nix}"`. Read the rest of the file: any later line that relied on the embedded quotes must quote `"$NIXROOT"` itself. | `bash -n configs/tmux-nix.sh`. Not testable off ft; say so in the commit body. |
| 3.6f | M13   | `modules/system/aliases.nix`        | Precheck `ls ~/Documents/dev/finance` fails. Delete the `spending` alias and its comment line.                                                                                                                  | Eval gate; `git grep -n spending -- '*.nix'` is empty.                         |
| 3.6g | M16   | `docs/manual-setup.md`              | On the "App Management permission" row, change the status to `manual` and drop "(activation warns)".                                                                                                            | `git grep -in 'activation warns' docs/` is empty.                              |

M7 waits for decision D1. M14 is Step 5.2. M15 is Step 6.1.

## Phase 4 — delete dead code

Every step here must leave behavior unchanged. One commit per row, message
`refactor(<scope>): drop <what>`. Run the eval gate after each `.nix` row.

| Step | Issue | File                                     | Precheck                                                                                                      | Change                                                                                                                                                                                                                                                                                                                                                                                                 | Extra verification                                                                                                                                                                    |
| ---- | ----- | ---------------------------------------- | ------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 4.1  | L1    | `modules/apps/starship.nix`              | `echo $STARSHIP_CONFIG` ends in `home-manager/configs/starship.toml`                                          | Delete the `xdg.configFile."starship.toml"` line. In `CLAUDE.md` and `README.md`, drop "starship" from the read-only symlink lists.                                                                                                                                                                                                                                                                    | `nix eval --json .#homeConfigurations.mac.config.xdg.configFile --apply 'f: f ? "starship.toml"'` prints `false`.                                                                     |
| 4.2  | L2    | `modules/apps/claude.nix`                | `ls -l ~/.config/claude/settings.json` is a regular file                                                      | In `claudeSettings`, delete the "Remove old hm symlink if present" comment with its `if … fi`, and the `chmod u+w "$settings"` line. Ask Darren first whether the work iMac's file is also regular.                                                                                                                                                                                                    | `nix eval --raw .#homeConfigurations.mac.config.home.activation.claudeSettings.data \| grep -c 'chmod'` prints `0`.                                                                   |
| 4.3  | L3    | `home.nix`, `darwin.nix`                 | `git grep -nE 'ZSH_SESSION_DIR\|state/sessions'` shows exactly two lines                                      | Delete the `home.nix` line that creates `state/sessions`; remove `ZSH_SESSION_DIR,` from the `darwin.nix` comment.                                                                                                                                                                                                                                                                                     | Same grep is empty.                                                                                                                                                                   |
| 4.4  | L4    | `flake.nix`                              | `git grep -nw system -- 'modules' 'home.nix' 'darwin.nix' 'lib'` shows no function argument named `system`    | Remove `system` from the `inherit (m) …` inside `specialArgs` only. It is still needed where `pkgs` is built.                                                                                                                                                                                                                                                                                          | The four `hm-*` drvPaths equal `/tmp/hm-baseline/hm-*`.                                                                                                                               |
| 4.5  | L5    | `lib/launchd-btm.nix`                    | `git grep -n excludeShellChecks` shows two lines, both in this file                                           | Delete the argument (with its default) and its use.                                                                                                                                                                                                                                                                                                                                                    | Darwin drvPaths still evaluate.                                                                                                                                                       |
| 4.6  | L6    | `modules/apps/git.nix`                   | `home.packages` lists `git` and `programs.git.enable = true` exists                                           | Remove `git` from `home.packages`, keep `gh`.                                                                                                                                                                                                                                                                                                                                                          | `nix eval --json .#homeConfigurations.mac.config.home.packages --apply 'ps: builtins.length (builtins.filter (p: (p.pname or "") == "git") ps)'` prints `1`.                          |
| 4.7  | L7    | `darwin.nix`                             | the line `brews = [ ];` exists                                                                                | Delete it.                                                                                                                                                                                                                                                                                                                                                                                             | Eval gate.                                                                                                                                                                            |
| 4.8  | L8    | `modules/system/env.nix`                 | `HISTFILE` is set here and `programs.bash.historyFile` in `home.nix`                                          | Delete the `HISTFILE` line. Move `"$HOME/Library/pnpm"` out of the unconditional `home.sessionPath` list into the existing `lib.optionals (tag == "mac")` part.                                                                                                                                                                                                                                        | `nix eval --json .#homeConfigurations.hetzner.config.home.sessionPath` has no `pnpm`; `.mac` still has it.                                                                            |
| 4.9  | L9    | `modules/services/nix-daemon/darwin.nix` | —                                                                                                             | In `launchd.daemons.nix-daemon.serviceConfig`, keep only `ProgramArguments` (with its `lib.mkForce`) and `RunAtLoad`. Boot-critical: do not touch `darwin-store`.                                                                                                                                                                                                                                      | `nix eval --json .#darwinConfigurations.mac.config.launchd.daemons.nix-daemon.serviceConfig` is byte-identical to `/tmp/hm-baseline/nix-daemon.json` (`diff`). If it differs, revert. |
| 4.10 | L11   | `modules/apps/drill.nix`                 | `grep -n experimental-strip-types modules/apps/drill.nix` matches once                                        | Remove the flag.                                                                                                                                                                                                                                                                                                                                                                                       | After `! re`, `drill --help` still runs.                                                                                                                                              |
| 4.11 | L13   | `scripts/copy-files.sh`, `home.nix`      | `grep -n '\$' configs/vscode-settings.jsonc configs/tmux.conf configs/alacritty.toml` hits only comment lines | Replace each `envsubst < src > dst` with `cp src dst` (keep any `chmod`/`mkdir`). Remove `gettext` from `home.packages` only if `git grep -n envsubst` is then empty. Fix "envsubst templating" in `CLAUDE.md` and the `home.nix` comment.                                                                                                                                                             | `bash -n scripts/copy-files.sh`; `git grep -n envsubst` is empty.                                                                                                                     |
| 4.12 | L14   | `configs/tmux.conf`                      | `grep -c '^#' configs/tmux.conf` is about 30                                                                  | Delete the commented-out binding blocks (they mention `/home/tsi` and `clip.exe`) and the second `pane-base-index 1`. Keep real explanatory comments.                                                                                                                                                                                                                                                  | `tmux -f configs/tmux.conf -L hmcheck start-server \; kill-server` exits 0.                                                                                                           |
| 4.13 | L15   | `configs/starship.toml`                  | `starship print-config git_metrics \| grep disabled` shows `true`                                             | Remove `$git_metrics` from the `format` string and delete the `[nodejs]` section if it has `disabled = true`.                                                                                                                                                                                                                                                                                          | `STARSHIP_CONFIG=$PWD/configs/starship.toml starship prompt > /dev/null` exits 0. `travel.sh` embeds this file's content: check `git grep -n git_metrics`.                            |
| 4.14 | L16   | `configs/vscode-settings.jsonc`          | the two empty-object keys exist                                                                               | Delete `"[python]": {}` and `"material-icon-theme.files.associations": {}`.                                                                                                                                                                                                                                                                                                                            | `dprint check configs/vscode-settings.jsonc`.                                                                                                                                         |
| 4.15 | L19   | `modules/apps/mdserve/*`                 | —                                                                                                             | Parse `--port` once, and exit with a usage error before the takeover if it is not an integer. Drop the `name` field where it always equals `slug` (server and `app.js`). Delete the unreachable "older server" fallback in `app.js`. Fix the "single markdown file" header in `mdserve.nix`. Use `enc(decodeURI(src))` in the `?p=` image branch. Leave `classifyCallout()` and `rankResults()` alone. | `node --check` on both JS files. After `! re`: open a doc with an image and run a search.                                                                                             |

## Phase 5 — remove duplication (one branch and PR per step)

### Step 5.1 — derive `hmManagedPlugins` (L10)

- File: `modules/apps/claude.nix`.
- Change: delete the hand-written `hmManagedPlugins` list and, after `commandPlugins`, add
  `hmManagedPlugins = lib.unique (skillPlugins ++ commandPlugins);`. In `claudePlugins`,
  replace `settings="$HOME/.config/claude/settings.json"` with the form used in
  `claudeSettings`: `settings="${config.xdg.configHome}/claude/settings.json"`.
- Verify: `nix eval --raw .#homeConfigurations.mac.config.home.activation.claudePlugins.data | grep 'for plugin in'`
  shows the same five plugin names as before the change (order may differ).

### Step 5.2 — one source for the BTM decision (M14)

- File: `modules/system/aliases.nix`.
- Change: where `sure` appends `btm-patch-nix.sh` under `profile == "personal"`, test
  `(import ../../profiles/macos.nix).${profile}.enableNixBtm` instead. The alias already sits
  inside `lib.mkIf (tag == "mac")`.
- Verify: `nix eval --raw .#homeConfigurations.mac.config.programs.zsh.shellAliases.sure`
  contains `btm-patch`; the same for `mac-work` does not; `ft` and `hetzner` still pass the eval
  gate. If Linux evaluation fails (the `server` profile has no entry in `macos.nix`), wrap the
  lookup in `lib.optionalString (tag == "mac")` and re-run.

### Step 5.3 — shared backup paths (L17)

- Files: `functions/_ui.sh`, `functions/anki-backup.sh`, `functions/anki-restore.sh`,
  `functions/logbook-backup.sh`, `functions/tsync.sh`.
- Change: in `_ui.sh` define

  ```zsh
  _BACKUP_ROOT="$HOME/Library/CloudStorage/Dropbox/_backup/claude"
  _ANKI_PROFILE="$HOME/Library/Application Support/Anki2/Darren Kuro"
  ```

  and replace the literal paths in the three backup files with them. Move `_tsync_warn` into
  `_ui.sh` as `_warn` and update its callers. Confirm first, in `scripts/source.sh`, that
  `_ui.sh` is sourced before the function files.
- Verify: `git grep -n 'CloudStorage/Dropbox/_backup' functions/` shows one line;
  `zsh -n` on all five; after `! re`, `anki-backup --dry-run` and `logbook-backup --dry-run`
  print the same paths as before.

### Step 5.4 — netusage: one renderer (L18)

- File: `modules/apps/netusage/netusage.py`.
- Change: give `_panel_lines()` an optional `show_pid` parameter and make `render()` call it,
  deleting the duplicated formatting. Fix the module docstring to say dual mode aggregates by
  name.
- Verify: `py_compile` as in 3.6d. After `! re`, Darren runs `netusage` in both modes and
  compares the columns with a screenshot taken before.

### Step 5.5 — merge the two mac import lists (L12)

- File: `home.nix`.
- Change: merge the two consecutive `lib.optionals isMac [ … ]` lists in `imports` into one,
  keeping the order and the comments.
- Verify: the four `hm-*` drvPaths equal `/tmp/hm-baseline/hm-*` (re-take the baseline at the
  start of Phase 5, since Phase 4 changed them).

## Phase 6 — docs and comments

### Step 6.1 — README matches the code (M15)

- File: `README.md`.
- Changes: where the machine key is called `name`, call it `machine`. Replace the `mac-work`
  description with "same toolchain as personal; only the GUI app list differs — see
  `profiles/macos.nix`", and remove the hand-copied list of work casks. Add `profiles/`,
  `lib/activation.nix`, `docs/` and `travel.sh` to the tree. Replace
  `--update-input <name>` with `nix flake update <name>`. Remove the hard-coded volume UUID in
  the troubleshooting section and say to look it up with `diskutil apfs list`.
- Verify: `git grep -n -E 'update-input|Notion' README.md` is empty.

### Step 6.2 — one source per topic (L21)

- Rule: architecture, conventions and workflow live in `CLAUDE.md`; install and troubleshooting
  live in `README.md`; `docs/manual-setup.md` holds only the manual checklist;
  `.claude/mac-setup.md` holds only what the checklist does not.
- Changes: keep the first-install command in `README.md` only and make `CLAUDE.md` point to it.
  In `README.md`, replace the targets table, the config-strategies section and the toggles
  section with one line each pointing to `CLAUDE.md`. Keep the dprint known-failures list in
  `CLAUDE.md` only and delete the copies in `.claude/lessons.md`. Keep the `/etc/zshrc` restore
  once in the README. Keep the Alfred license note in `docs/manual-setup.md` only.
- Verify: `git grep -n 'run nix-darwin -- switch'` shows one line.

### Step 6.3 — stale comments (L20)

One commit, `docs: fix stale comments`. Each line is a precheck and a fix.

- `CLAUDE.md`, `modules/system/aliases.nix`, `README.md`: the list of bumped inputs
  ("claude-config, bocal") omits `drill`. Replace each enumeration with "own inputs (`INPUTS`
  in `scripts/bump-own.sh`)". Add `drill` to the flake-input list in CLAUDE.md's Claude/apps
  description where inputs are named.
- `CLAUDE.md`: the `dprint fmt` language list omits shell, C/C++, Rust and Swift; replace the
  list with "everything in `dprint.json`".
- `CLAUDE.md`, `README.md`, `darwin.nix`: text that says services have a `home.nix` half. No
  service has one (`git ls-files modules/services`). Say "`darwin.nix` (+ `spec.nix` when two
  files share facts)".
- `modules/apps/unison.nix`: "the two profiles below" becomes "the three profiles below".
- `profiles/macos.nix`: the comment naming a "cal.com notice agent" becomes "the
  locations-archive agent".
- `modules/system/aliases.nix`, `scripts/source.sh`: delete the "moved to …" breadcrumb
  comments for aliases that no longer exist there.
- `functions/tidy.sh`: the comment saying ".docker is safe here" contradicts the note below it;
  delete it. Reconcile `.yarn` ("can't be XDG'd" vs deleted when empty) by fixing the comment.
- `functions/_preamble.sh`: "Both arrays" becomes "The three arrays"; delete the paragraph
  about glob sort order.
- `scripts/btm-patch-nix.sh`: extend the header to name all four jobs listed in `CLAUDE.md`.
- `functions/ccr.sh`: say in the header that it always passes
  `--dangerously-skip-permissions`.
- `functions/claude-usage.sh`: bare `rm` becomes `/bin/rm`, matching the other functions.
- `functions/gloc.sh`: delete the duplicated EXIT trap line.
- `functions/archive.sh`: do not print "No new folders to hide" after a dry run that listed
  some.
- `functions/search.sh`: it declares `LINUX` but needs `open`; set `INSTALL_TAG=(MAC)`.
- `.claude/lessons.md`: correct the claim that all functions call `/bin/rm` explicitly, and the
  alias-expansion note (aliases expand only when a file is re-sourced in a live shell).
- Verify: `zsh -n` on each touched function file, eval gate, `dprint check` on touched docs.

## Phase 7 — final verification

1. Eval gate: six `ok`.
2. `for f in functions/*.sh; do zsh -n "$f" || echo "FAIL $f"; done` prints nothing.
3. `for f in scripts/*.sh travel.sh configs/tmux-nix.sh; do bash -n "$f" || echo "FAIL $f"; done`
   prints nothing except the known zsh file `scripts/nix-prepend-path.sh`.
4. `dprint check` fails only on the three known zsh files.
5. `nix run nixpkgs#deadnix -- -q .` prints nothing.
6. `git status --short` is empty and `git log origin/main..main` is empty.
7. Ask Darren to run `! re`, then in a new shell: `doctor`, `upgrade --dry-run`,
   `tidy --dry-run`, `backup --dry-run`. All must finish without an error line.
8. Ask Darren to run `! sure` (Phase 4.9 and 5.2 touch the system half), then
   `launchctl print system/org.nixos.nix-daemon | grep -c state` prints at least `1` and
   `nix store info` works.
9. On the work iMac: `! re` and `doctor`. On ft and hetzner: `re` and open a new shell.
10. Set this file's `Status:` line to `done <date>` and move it to `.claude/_archive/` per the
    organize skill's working-notes rule.

## Checked and fine — do not re-investigate

- `stat -f` in `archive.sh` and `upgrade.sh`: `stat`, `find`, `ls`, `du`, `date` resolve to the
  BSD system binaries; only `sed` is GNU.
- `configs/gitignore` `Icon` entry really is `Icon\r\r`.
- `lib.mkForce` on the nix-daemon `ProgramArguments` is needed.
- `store-mount.nix` / `spec.nix` sharing, `linux-ft.nix` as a placeholder, and the empty
  "Temporary items" table in `CLAUDE.md` are intentional.
- Every file in `scripts/` has a caller. Every `modules/apps/*.nix` and `modules/system/*.nix`
  is imported. Every file in `configs/` has a consumer except the mobileconfig draft (D6).
- `logbook-backup.sh`, `tsync.sh` plumbing, `bump-own.sh` conflict loop, `dropbox-sync.swift`,
  `load-nix.sh`, `work-preflight.sh` and `lib/activation.nix` show no defects.
- `travel.sh` repeating `pull`/`run`/`clean` is inherent to a self-contained file.
- No `todo.md` item is already done.

## Execution log

- D1 decided: `pronounce` removed (fe28803). D2 decided: Alfred `oldDir` shim removed after checking the iMac (eaab808). D3 decided: server gating (dd6988f) — `hx` aliases to `nvim` there instead of gating every `hx $HM/…` alias.
- 3.3: XDG compinit is the hm `completionInit` option; one `compinit` left in the generated `.zshrc` (checked by eval).
- 4.15: kept mdserve's `name` field and the `/list` fetch fallback — `name` is part of the `rankResults` exercise contract, and the catch also covers a fetch race. Snippet offset on case-folding not changed.
- 5.4 skipped: the two netusage renderers differ in widths and a PID column, so merging adds code; only the docstring was fixed.
- 6.2 mostly skipped: README is the human page and CLAUDE.md the agent page, so overlapping summaries stay. Removed only the duplicate `/etc/zshrc` note inside README and fixed the contradictions.
- 6.3: `.yarn` in tidy is consistent (approved when used, removed while empty); `gloc.sh` has one trap, not two. Both left alone.
- D4: `clauded` dropped, `ccd` kept (af21bd8). D5: confirmed dead (Python extension 2025.20.1 has no `python.linting.*`, no flake8 extension) and dropped (d0bea76). D7: the whole Rust set (cargo, clippy, rustfmt, rust-analyzer) moved beside `rustc` to macOS only (aa0f275). D6: tabled, see `todo.md`.
- Extra on request: Dock shows Anki in place of Obsidian (c19b4fc); hm `CLAUDE.md` now says commit everything straight to `main`, no PRs (1ea6fd6).
- New: `anki-backup.sh` and `anki-restore.sh` now use zsh `(N)` globs, so they join the shfmt known failures (CLAUDE.md).
