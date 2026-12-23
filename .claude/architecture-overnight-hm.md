# Overnight 2026-12-22/23, hm lane (L4): functions, tests, doctor

Status: done (steps 0–15, 2026-12-23, see Run log; 16–18 optional: done, each one revertible commit awaiting Darren's veto; 19 and the server-infra § A6 callers done 2026-12-23)

Decisions come from `~/Documents/tasks/.claude/architecture-overnight-2026-12-22.md` § 3 (this lane),
§ 8 "Consumer" (step 19 only) and § "Subagent rules" (binding for every stage: read it first).
Implementer: Opus. Planner and reviewer: Fable. One step = one commit, in the order below.

## Hard limits

- Never run `re`, `sure`, `upgrade`, `home-manager switch`, `darwin-rebuild switch` or an `activate`
  script. The `block-rebuild.sh` hook also blocks any Bash call whose text has `re` or `sure` in
  command position, **including a heredoc line that starts with one**: write file content with the
  Edit/Write tools, never with a Bash heredoc.
- Never touch `scripts/bump-own.sh`, `scripts/btm-patch-nix.sh`, `flake.nix` (reading and linting
  them is fine).
- Do not edit a file nix reads into the build: `scripts/{source,load-nix,nix-prepend-path,ssh-keychain,repeat-rate,copy-files}.sh`,
  `scripts/set-app-icon.js`, anything under `modules/`, `lib/`, `profiles/`, `configs/`, `home.nix`,
  `darwin.nix`. Nothing in this plan needs it. Consequence, used as a check: **no step changes what
  gets built, so every config's drvPath stays equal to the baseline taken in step 0.** A changed
  drvPath means a mistake (or someone else's commit: re-baseline after a `git pull --rebase`).
- `scripts/source.sh` is baked into `.zshrc` at build time (`home.nix` `initContent`), so a new
  `functions/_*.sh` helper file would not load until a rebuild. New shared helpers go **into
  `functions/_ui.sh`**.
- `functions/*.sh` are sourced live by every new shell on this Mac, including the Bash tool shell
  of every other overnight lane. Never save an untested edit there: edit a staged copy, test it in
  `zsh -f`, then copy it in (workflow below).
- Commit after every step and push (`origin` = `git@github.com:darrenkuro/home-manager.git`; `gh`
  account darrenkuro). House format `type(scope): subject`, no body, no trailer, nothing naming
  Claude or AI. Stage only your own files (`git add <file>…`, never `-A`). Never force-push; on a
  rejected push `git pull --rebase` then push. Lane L9 may commit here too.
- No `rm` through the Bash tool. Paths to delete go under PENDING DELETIONS in the report. (The
  test file removing its own `mktemp` sandbox from inside the script is fine.)
- Nothing on another machine: no `git pull` on the iMac, Hetzner or ft. Read-only ssh is fine.
- US English. `dprint fmt <changed files>` before each commit, except the files shfmt cannot parse
  (`functions/{tidy,noise,anki-backup,anki-restore}.sh`: hand-format) and `tests/*.zsh` (not
  covered by dprint: hand-format in the same style, 4 spaces, `> /dev/null` spacing).
- Never run for real tonight: `tidy`, `archive`, `upgrade`, `backup`, `anki-backup`,
  `logbook-backup`, `git-init`, `tsync`, `work`, `btreset`, `clipreset` (only inside the test
  sandbox, or with `--dry-run` where one exists). `doctor` is read-only and may be run.

## Facts checked while planning (2026-12-22, MacBook)

- zsh 5.9.2 ships a completion function `_tilde`; `functions/_ui.sh` defines its own `_tilde`, which
  replaces it: that is the `~<TAB>` bug. No other function of ours has a namesake in `$fpath`.
  `_tilde` is used in `_ui.sh:27`, `tidy.sh` (7×), `archive.sh` (2×), `doctor.sh` (5×); nowhere in
  claude-config or the Alfred prefs.
- Functions defined at call time (they stay in the shell after one run): `tidy` → `_free_bytes
  _human _section_end _section _safe_rm _in_use _clear_contents`; `archive` → `_scan_mdfind
  _scan_fd _scan_candidates`. `gloc.sh` defines the unprefixed `normalize_repo_url`. `doctor` leaks
  the variable `_f` (line 143, no `local`). `icon.sh` is parked (`INSTALL_TAG=()`): leave it.
- `zsh -n` passes on every file. `bash -n` fails on `tidy`, `anki-backup`, `anki-restore`, `clean`.
  shellcheck cannot parse `tidy`, `noise`, `anki-backup`, `anki-restore`, and misreads
  `scripts/nix-prepend-path.sh` (zsh arrays). With `shell=bash` and SC2034/SC1090/SC1091 off, what
  is left: `_ui.sh:27` SC2088, `archive.sh` SC2329 ×2, `doctor.sh:57` SC1083 ×2, `git-init.sh:15`
  SC2155, `pull.sh:6` SC2164, `run.sh:8` SC2035, `upgrade.sh:112` SC2016, `travel.sh:28` SC2174,
  `travel.sh:33` SC2317. `bump-own.sh` and `btm-patch-nix.sh` are clean.
- Config names: `nix eval --json .#homeConfigurations --apply builtins.attrNames` → `ft hetzner mac
  mac-work`; `darwinConfigurations` → `mac mac-work`. One `drvPath` eval takes 3.5–6 s (all six ≈
  30 s); Linux configs evaluate fine on the Mac.
- **Applied generation = repo, exactly, with no stamp and no rebuild:**
  `readlink ~/.local/state/home-manager/gcroots/current-home` equals
  `nix eval --offline --raw "$HM#homeConfigurations.mac.activationPackage.outPath"` (both
  `…49a6lxjy…-home-manager-generation` at `3f5298f`). 3.3–4.4 s per eval; nix's own eval cache does
  not help (`nix path-info` on an unbuilt path queries the binary caches for ~15 s: do not use it).
  The home-manager generation embedded in the nix-darwin system is a different path
  (`darwinConfigurations.mac.config.home-manager.users.$USER.home.activationPackage.outPath`,
  `…6lbwjlq3…`), so after a `sure` the applied generation should match that one instead (expected,
  not observable tonight). `flake.nix` passes no `self` to the modules, so the commit hash itself
  cannot be baked in without touching `flake.nix`.
- The applied system (`/nix/var/nix/profiles/system`, link dated 2026-12-16 10:39) nearly always
  differs from the repo's, because the system embeds home-manager and `re` moves on without it. An
  exact system comparison would say "run sure" forever, so the system half is a hint by date and
  path. `git log --since=@<epoch> -- <paths>` works.
- The iMac answers `ssh -o BatchMode=yes work`. `zsh -lc 'source "$HM/scripts/source.sh" && doctor'`
  runs its doctor there with `$HM`, `$HM_TAG` and the nix PATH set and no keychain prompt (the
  prompt lives in `.zshrc`, which `-lc` skips). The keychain stays locked
  (`security show-keychain-info ~/Library/Keychains/login.keychain-db` exits 36), which makes two
  checks fail falsely today: gh login and signing-key registration. Claude login and GitHub SSH
  auth still pass. The iMac's hm is at `c2ef82d` (old doctor).
- `softwareupdate --list --no-scan` answers offline in 1.4 s; pending updates carry
  `Action: restart`. Deleted-but-open files are useless as a reboot signal (1.7 GB of them 12 h
  after a boot).
- `status-get` does not exist yet (`~/Documents/dev/server-infra/scripts/status/` is L9's to build).
- History (`~/.local/state/zsh/history`, since 2026-01-29): `git-init` 0, `gloc` 0, `sync-local` 0,
  `sync-cloud` 0, `pull` 3 (last 2026-02-02). `gi = "git-init"` is an alias in `modules/apps/git.nix`.

## How every step runs

Stage dir: `<scratchpad>/hm-stage` (your session's scratchpad; list it under PENDING DELETIONS).

1. Refresh the stage: `rsync -a "$HM"/{functions,scripts,tests} "$HM/.shellcheckrc" <stage>/`
   (skip what does not exist yet).
2. Edit the staged files only. `zsh -n` each one. Run `zsh -f <stage>/tests/functions.zsh`: the test
   file finds its repo root from its own path (`${0:A:h:h}`), so the stage tests itself. Try the
   changed command by hand in `zsh -f` with `HM=<stage>` (dry-run or sandbox only).
3. Copy the changed files into `$HM` in **one** `cp` call (a shell opened mid-copy must not see half
   a rename). `git add` new files.
4. Gate, in the real repo: `scripts/check.sh` (from step 3 on; before that, by hand:
   `zsh -n` on the changed files, `zsh -f tests/functions.zsh`, and the six nix evals). All green,
   and the six drvPaths equal the step-0 baseline.
5. `dprint fmt <changed files>` (see the exceptions above). Run `dprint check <file>` before your
   first edit of a file: if it was not clean to begin with, hand-format your lines and leave the
   rest. If dprint changed anything, run the gate again.
6. Commit, push, `git status -sb` shows nothing ahead of `origin/main`.

A step whose gate cannot be made green is reverted in the working tree (restore the files from
`git show HEAD:<path>` into place, no `git checkout --`, no `rm`) and reported as failed; go on
with the next step that does not depend on it.

## Steps

### 0. Preflight, baseline, commit this plan

- Read `CLAUDE.md`, `.claude/lessons.md`, `.claude/todo.md`, `functions/_preamble.sh`, `_ui.sh`,
  `scripts/source.sh`, and `functions/{doctor,tidy,archive,gloc}.sh` end to end.
- `git status -sb` clean and level with `origin/main`; `gh auth status` shows darrenkuro active.
- Baseline into the scratchpad: the six paths
  `nix eval --raw .#homeConfigurations.<m>.activationPackage.drvPath` (ft, hetzner, mac, mac-work)
  and `.#darwinConfigurations.<m>.system.drvPath` (mac, mac-work); and
  `doctor > <scratch>/doctor-before.txt 2>&1` run as
  `HM_TAG=MAC HM_PROFILE=PERSONAL HM_NAME=MAC zsh -f -c 'source "$HM/scripts/source.sh"; doctor'`.
- Commit: `docs(plan): add the overnight hm lane plan` (this file only).

### 1. Test file, current behavior only

New `tests/functions.zsh`, plain zsh, no framework. Run: `zsh -f tests/functions.zsh`.

- Root from `${0:A:h:h}`; never trusts `$HM` from the environment.
- One sandbox per run: `mktemp -d "${TMPDIR:-/tmp}/hm-tests.XXXXXX"`; inside it `HOME`,
  `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_STATE_HOME`; `GIT_CONFIG_GLOBAL=/dev/null`,
  `GIT_CONFIG_SYSTEM=/dev/null`. Removed by the script at exit (`/bin/rm -rf`, only after checking
  the path matches `*/hm-tests.*`).
- Each test is a function run in a subshell with its output captured: exit 0 pass, 77 skipped,
  anything else fail (print the captured output). Last line `N passed, M failed, K skipped`; exit 1
  on any failure. An optional first argument filters tests by name.
- Helpers: `load <TAG> <PROFILE> <NAME>` (sets `HM=$ROOT`, `HM_TAG`, `HM_PROFILE`, `HM_NAME`, sources
  `scripts/source.sh`), `plain` (strips ANSI and `\r`), `eq <got> <want> <label>`,
  `has <text> <needle>`. Mac-only tests exit 77 when `$OSTYPE` is not `darwin*` (the file must also
  pass on Hetzner and ft).
- Tests:
  1. **load**: for (MAC, PERSONAL, MAC), (MAC, WORK, MAC-WORK), (LINUX, PERSONAL, FT), (LINUX,
     SERVER, HETZNER): with every name from every `REQUIRED_TOOLS=(…)` line stubbed as a function
     (so the result does not depend on the machine), sourcing prints nothing, and the set of
     functions not starting with `_` equals a table written in the test. Derive the four tables from
     the `INSTALL_TAG` / `INSTALL_PROFILE` lines and read them once against the files. MAC PERSONAL
     today: `anki-backup anki-restore archive awake backup btreset ccr claude-usage clean clipreset
     dbx-cloud dbx-local dbx-status doctor git-init gloc lman logbook-backup noise pull run search
     sync-cloud sync-local tidy tsync upgrade vcompress work`, plus the known stray
     `normalize_repo_url` (an explicit exception, removed in step 5).
  2. **preamble** (fake function files in a sandbox `HM`, with copies of `_preamble.sh`, `_ui.sh`,
     `scripts/source.sh`): tag mismatch → function absent, no output; profile gate; a missing tool →
     one stderr warning naming the file and the tool, function absent; `INSTALL_TAG`,
     `INSTALL_PROFILE`, `REQUIRED_TOOLS` unset afterwards.
  3. **`_span`**: 0 → `0m`, 7199 → `119m`, 7200 → `2h`, 172799 → `47h`, 172800 → `2d`.
  4. **`_tilde`**: `$HOME/a b` → `~/a b`; `/tmp/x` and bare `$HOME` unchanged.
- Gate by hand (no `check.sh` yet). Commit: `test(functions): add a plain zsh test file`.

### 2. `.shellcheckrc`, findings cleared

- New `.shellcheckrc`: `shell=bash`; `disable=SC2034` (INSTALL_TAG / REQUIRED_TOOLS are read by
  `_check_preamble`), `disable=SC1090,SC1091` (sourced paths are runtime values). One comment line
  each saying why.
- Clear the rest with the smallest edit, each tried in `zsh -f`: `doctor.sh:57` quote
  `'@{upstream}..'`; `git-init.sh:15` split declare and assign; `pull.sh:6` end the chain with
  `|| return`; `run.sh:8`, `travel.sh:28`, `travel.sh:33` fix or disable inline; `_ui.sh:27` and
  `upgrade.sh:112` inline `# shellcheck disable=SCxxxx  # reason` (the repo's existing form). Leave
  `archive.sh` SC2329 for step 6.
- zsh-only files get no shellcheck: `functions/{tidy,noise,anki-backup,anki-restore}.sh`,
  `scripts/nix-prepend-path.sh`. No edit to any nix-read script (hard limits).
- Verify: `shellcheck <every other functions/*.sh scripts/*.sh travel.sh>` prints only the two
  `archive.sh` notes. Commit: `chore(lint): add .shellcheckrc and clear the findings`.

### 3. `scripts/check.sh`, the one gate

New `scripts/check.sh` (bash, `#!/usr/bin/env bash`, mode 755, itself shellcheck-clean), run from
anywhere (`cd "$(dirname "$0")/.."`). `scripts/check.sh` runs all four parts; `--fast` skips the nix
evals. Each part prints one line per file or config, failures with their output; exit 1 if any part
failed.

1. **Syntax**: `zsh -n` on `functions/*.sh`, `tests/*.zsh`, the zsh init scripts
   (`scripts/{source,load-nix,nix-prepend-path,ssh-keychain,repeat-rate}.sh`) and `travel.sh`;
   `bash -n` on the scripts with a bash shebang, `scripts/copy-files.sh` and `travel.sh`.
2. **shellcheck** on everything in part 1 except a `zsh_only` array (the five files of step 2, with
   the reason in a comment); any finding fails. No `shellcheck` on PATH (Hetzner) → say "skipped",
   do not fail.
3. **Tests**: `zsh -f tests/functions.zsh`.
4. **Nix**: names from `nix eval --json .#<set> --apply builtins.attrNames` (never hard-coded), then
   `nix eval --raw .#homeConfigurations.<m>.activationPackage.drvPath` and
   `.#darwinConfigurations.<m>.system.drvPath`; print each drvPath (compare with the baseline).
   Warn when `git status --porcelain` lists untracked `.nix` files (the flake does not see them).

Docs in the same commit: `CLAUDE.md` Commands block, replace the `shellcheck functions/*.sh
scripts/*.sh` line with `scripts/check.sh` and a comment naming its four parts; add to Workflow
"run `scripts/check.sh` before every commit"; in "Shell Functions" name `tests/functions.zsh`.
`README.md` Project Structure: add `tests/`, mention `check.sh` under `scripts/`.
Commit: `chore(check): add scripts/check.sh as the commit gate`.

### 4. `_tilde` → `_tildify`

- One pass over `functions/{_ui,tidy,archive,doctor}.sh` (15 places). Comment at the definition:
  zsh's completion system owns the name `_tilde` (it completes `~<TAB>`); ours replaced it.
- Tests: rename test 4; new **no-shadow** test: after `load`, no function defined by our files has
  a namesake file in any `$fpath` directory (`zsh -f` keeps the compiled-in fpath, which holds
  `_tilde`), and `_tilde` is not a function.
- After the commit, in a new interactive shell: `zsh -ic 'whence -v _tilde _tildify'` → `_tilde` is
  an autoload function of the completion system, `_tildify` comes from `_ui.sh`. Shells already
  open keep the old function until closed (morning note).
- Commit: `fix(ui): rename _tilde so ~<TAB> completes again`.

### 5. `gloc`: namespace its helper

- `normalize_repo_url` → `_gloc_repo_url` (definition and call). Nothing else.
- Tests: drop the exception from the load tables; **helper-name rule**: every function starting with
  `_` is one of the shared ones (`_check_preamble _header _task _done _fail _skip _warn _item
  _tildify _span`) or is named `_<word>_…` where `<word>` is the first `-`-separated word of a
  public command (`_tsync_*`, `_dbx_*`, `_work_*`, `_gloc_*`). `_gloc_repo_url`: `user/repo`,
  `/user/repo.git` with spaces around, an `https://github.com/…` and a `git@github.com:…` URL.
  **gloc leak**: with `git` and `tokei` stubbed, `gloc a/b` returns 0, and with a failing `git`
  stub 1; both leave the function list and the global parameter list unchanged (snapshot
  `${(k)functions}` and `${(k)parameters}` before and after; ignore zsh's own bookkeeping names).
- Commit: `refactor(gloc): namespace the url helper`.

### 6. `archive`: helpers out of the function body

- `_scan_mdfind`, `_scan_fd`, `_scan_candidates` → top-level `_archive_scan_mdfind`,
  `_archive_scan_fd`, `_archive_scan_candidates`, placed between the preamble and the header
  comment. They keep reading `hide_patterns` and `deep` from `archive`'s locals (zsh dynamic
  scope): say so in a two-line comment. Clear the SC2329 notes (the functions are called through
  `$scan`: inline disable with that reason, if shellcheck still reports them).
- Tests (Mac only): sandbox with `_archive/` and `x/_trash/`; `mdfind` stubbed to print them,
  `mdutil` stubbed; `archive --dry-run` prints both, hides neither (`stat -f %Xf`); `archive` hides
  both; a second run prints "No new folders to hide"; `archive --bogus` returns 2; no new function
  or global parameter after a run; with `setopt warn_create_global` set around the call, stderr has
  no "created globally" line.
- Commit: `refactor(archive): stop defining helpers at call time`.

### 7. `tidy`: helpers out of the function body

- The seven nested functions → top-level `_tidy_free_bytes`, `_tidy_human`, `_tidy_section_end`,
  `_tidy_section`, `_tidy_safe_rm`, `_tidy_in_use`, `_tidy_clear_contents`, same bodies, with a
  comment listing the `tidy` locals they use through dynamic scope (`dry_run`, `section_free`,
  `removed`, `open_paths`, `total_freed`). Update the header comment's two references (`_safe_rm`,
  `open_paths`). Hand-format (shfmt cannot parse this file); keep the diff to moves and renames.
- Tests (Mac only). **Sandbox rule, checked by a guard at the top of every tidy test, which exits 99
  otherwise:** `$HOME` is inside the `hm-tests.*` dir; `PATH` is one sandbox dir holding symlinks
  to exactly the harmless tools tidy needs (`awk sed grep du cut tail head tr wc readlink ls find
  cat mkdir sort stat date`, taken from `/usr/bin` and `/bin`); and `brew xcrun pnpm colima docker
  nix-collect-garbage diskutil lsof` are stub functions. An unstubbed command is then "not found",
  never the real one. Without the `xcrun` stub tidy would delete real simulator caches.
  1. **dry run**: sandbox home with `.node-gyp/`, `.lesshst`, `Library/Caches/{a,b}/f`, `.cache/x`,
     an unlisted `.weird`, and `.npm` with `npm_config_cache` set. `lsof` stub reports
     `Library/Caches/a/f` open (print the resolved path, `${HOME:A}/…`). Expect: exit 0; "would
     remove ~/.node-gyp"; "kept 1 in use"; the drift line for `.npm`; the unlisted line for
     `.weird`; the file tree identical before and after; no output line containing the real home.
  2. **usage**: `tidy --bogus` returns 2.
  3. **real run in the sandbox**: `.node-gyp` gone; `Library/Caches/a` kept, `b` gone,
     `Library/Caches` itself still there; a junk entry that is a symlink into `/nix/store` is
     skipped; with an `lsof` stub that prints nothing, the caches are not cleared and a ✗ line says
     so.
  4. **no leak**: as in step 6, for `tidy --dry-run`.
     If the sandbox guard cannot be made airtight, ship tests 1, 2 and 4 only and say so.
- `CLAUDE.md` "Shell Functions": add the rule in one sentence (helpers are top-level, named
  `_<command>_…`, never defined inside a command; `tests/functions.zsh` enforces it).
- Commit: `refactor(tidy): stop defining helpers at call time`.

### 8. `doctor`: one function per area (pure move)

- Split the 370-line body into top-level functions in the same file, same order, same output:
  `_doctor_shortcuts`, `_doctor_alfred`, `_doctor_claude`, `_doctor_gh`, `_doctor_key` (key file,
  GitHub SSH auth, signing key), `_doctor_pushurl`, `_doctor_hetzner`, `_doctor_disk`,
  `_doctor_jobs`, `_doctor_backups`, `_doctor_wakatime`, `_doctor_touchid`, `_doctor_apps` (Slack,
  Dropbox, Brave). `doctor` keeps `local _issues=0`, the header, the calls (with today's
  `HM_PROFILE` conditions) and the summary; each part declares its own locals and adds to
  `_issues` through dynamic scope. The hetzner part needs the key path: a small
  `_doctor_key_path` printing it, used by both. Make `_f` local.
- Verify: the step-0 command again → `diff doctor-before.txt doctor-after.txt` differs only in
  numbers that move with time (log ages, GB free). And
  `zsh -f -c 'setopt warn_create_global; source …; doctor' 2>&1 | grep 'created globally'` prints
  nothing.
- Commit: `refactor(doctor): split the checks into one function per area`.

### 9. `doctor`: real problems as ✗

- `_doctor_bad <message> [fix line]…`: `_fail` the message, `_item` each fix line, `_issues` + 1.
  Replace every `_skip` + `_item` + `_issues` triple with it. `_warn` (▲) stays for "can't tell",
  never counted. Summary: `_fail "$_issues issue(s) need attention"`, and `doctor` returns 1 when
  `_issues` > 0 (0 otherwise).
- Header comment: the legend (● ok, ✗ problem, counted; ▲ can't tell or hint, not counted).
  `docs/manual-setup.md`: one sentence with the same legend.
- Tests: `_doctor_bad` prints ✗ and its fix lines and raises `_issues` by exactly one.
- Verify by hand: `doctor` on this Mac; every former "○ … (skipped)" problem is now ✗.
- Commit: `feat(doctor): show real problems as ✗`.

### 10. `doctor`: Linux subset (ft, Hetzner)

- `INSTALL_TAG=(MAC LINUX)`. `doctor` picks the parts by `$HM_TAG` and `$HM_PROFILE`:

  | Part                              | Mac personal | Mac work | ft (Linux personal) | Hetzner (Linux server) |
  | --------------------------------- | ------------ | -------- | ------------------- | ---------------------- |
  | shortcuts, alfred, claude         | yes          | yes      | no                  | no                     |
  | gh                                | yes          | yes      | darrenkuro only     | no                     |
  | key: file present                 | yes          | yes      | yes                 | yes                    |
  | key: GitHub SSH auth, signing key | yes          | yes      | yes                 | no                     |
  | pushurl, jobs, touchid, apps      | yes          | yes      | no                  | no                     |
  | hetzner over ssh                  | yes          | no       | no                  | no                     |
  | server health, run locally        | no           | no       | no                  | yes                    |
  | disk                              | Data volume  | same     | `$HOME` filesystem  | no (in server health)  |
  | backups                           | yes          | no       | no                  | no                     |
  | wakatime                          | yes          | yes      | yes                 | no                     |

- Server health, shared by the Mac's ssh round trip and Hetzner itself: `_doctor_server_probe`
  prints the POSIX script that is the heredoc today; `_doctor_server_report <label> <output>` holds
  the parsing and the lines printed. Mac: `_doctor_server_probe | ssh … hetzner sh -s`; on Hetzner:
  `_doctor_server_probe | sh -s`. Still exactly one ssh round trip.
- Linux gh: darrenkuro logged in and active is enough (no work account expected there).
- Read every part that now runs on Linux for Mac-only commands (`security`, `plutil`, `defaults`,
  `/usr/bin/stat -f`, `pgrep -xq`, `launchctl`, `bioutil`); the Linux disk check is
  `df -Pk "$HOME"`, same 10 % free rule.
- Tests: with every `_doctor_*` part stubbed to append its name to a file, `doctor` under each of
  the four (tag, profile) pairs calls exactly the table's list. `_doctor_server_report` on canned
  probe output: all good; a failed unit; an unhealthy container; disk at 85; `unit ?` and `ctr ?`
  (▲, not counted); no `ok` line (ssh failed).
- Cannot be run on a real Linux box tonight (no pull there): say so in the report.
- `docs/manual-setup.md` intro: doctor runs on every machine, with fewer checks on Linux.
- Commit: `feat(doctor): add a Linux subset for ft and hetzner`.

### 11. `doctor`: pending-reboot hint

A hint is a ▲ line, never counted.

- Linux, and inside the server report: `/var/run/reboot-required` → "reboot pending", with up to
  three package names from `/var/run/reboot-required.pkgs` when readable (extend the probe to print
  them). In the server report the reboot line moves out of the counted problems into this hint, and
  names `dev/server-infra/scripts/hetzner-reboot.sh` (Darren picks the window).
- Mac, new `_doctor_reboot`: (a) `softwareupdate --list --no-scan` lines with `Action: restart` →
  "macOS update waiting for a restart: <titles>"; (b) uptime from `sysctl -n kern.boottime` of 14
  days or more → "up N days, restart when convenient". Nothing found → no line.
- Tests: the server report with a `reboot` line → ▲, `_issues` unchanged; `_doctor_reboot` with
  stubbed `softwareupdate` and `sysctl` (update pending; 20 days up; neither).
- Commit: `feat(doctor): hint at a pending reboot`.

### 12. `doctor`: hm drift

New `_doctor_hm`, first part on every machine. Three questions, three lines.

1. **Repo state** (git only). First
   `GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=5' git -C "$HM" fetch -q` (a failure
   only adds "as of the last fetch" to the behind count). Then: uncommitted (`git status
   --porcelain`, tracked and untracked counted apart), not pushed (`rev-list --count
   @{upstream}..HEAD`), behind (`HEAD..@{upstream}`). All zero → ● "hm repo (clean, pushed, up to
   date)"; else one ✗ with a fix line per kind (commit: flakes only see tracked files; `git -C $HM
   push`; pull: on a Mac `re` pulls first, on Linux `hmpll` then `re`). No upstream → ▲.
2. **Home applied, exact.** `applied` = `readlink
   "${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/gcroots/current-home"` (fallback: the
   resolved `…/nix/profiles/home-manager`). `m` = `$HM_NAME` lowercased with `tr` (keep the file
   bash-parsable). `want` = `nix eval --offline --raw
   "$HM#homeConfigurations.$m.activationPackage.outPath"`. Equal → ● "hm applied (generation
   matches the repo)". Not equal, on a Mac: also evaluate
   `"$HM#darwinConfigurations.$m.config.home-manager.users.$USER.home.activationPackage.outPath"`;
   equal to that → ● "(applied by sure)". Otherwise ✗ "hm not applied: a rebuild would change this
   machine", fix "run: re", then as context up to five commits newer than the generation link
   (`git log --since=@<link mtime>`; mtime with `/usr/bin/stat -f %m` on a Mac, `stat -c %Y` on
   Linux, picked by `$HM_TAG`). `nix` missing, the eval failing, or no generation link → ▲ "can't
   tell" with the first `error:` line (with `--offline`, a pulled `flake.lock` whose inputs were
   never fetched here fails fast: the rebuild fetches them).
   The eval reads the working tree, as a rebuild would, so uncommitted tracked edits count.
   Print `_task "hm applied (evaluating…)"` first: an eval takes about 4 s.
   **Cache**, so only the first run after a change pays: file
   `${XDG_CACHE_HOME:-$HOME/.cache}/hm/doctor-want-$m`, first line the key `<HEAD sha>-<cksum of
   "git diff HEAD">`, then `<attr> <outPath>` lines; a different key empties it. (`tidy` clears
   `~/.cache`: one slow run after.)
3. **System half, Mac only, a hint.** Only when the darwin attr was not needed or did not settle
   it: commits newer than the `/nix/var/nix/profiles/system` link (`/usr/bin/stat -f %m`, the
   link's own mtime) that touch `darwin.nix profiles lib modules/services scripts/btm-patch-nix.sh`
   → ▲ "N commit(s) since the last sure (<date>) touch the system half", the commits as items,
   "run: sure". None → no line. The path list sits in one variable with a comment: keep in step
   with what `darwin.nix` imports. Today this lists `c2783d6` (a parked service's file): expected,
   the next `sure` clears it.

- Make the pieces testable: paths and link locations are parameters with defaults, `nix` and
  `/usr/bin/stat` are called by name so a test can stub them.
- Tests (git on a sandbox repo with a bare "origin"; `git -c user.name=t -c user.email=t@t -c
  commit.gpgsign=false`): clean and pushed; dirty; untracked; ahead; behind; no upstream. Applied
  with a `nix` stub: equal; not equal then equal on the darwin attr; not equal on both (✗ and the
  commit list); stub failing (▲); cache: a second call does not invoke the stub, a new commit does.
  System hint: a fake link with an old mtime and commits touching `darwin.nix` and `functions/x`
  → only the first is listed.
- Verify on this Mac: `doctor` says ● clean and ● applied (the tree is clean after your push and no
  step changes the build), plus the ▲ for `c2783d6`; a second run is fast. Then, in the stage copy
  only, prove the ✗ path with a scratch clone:
  `git clone -q "$HM" <scratch>/hm-clone`, change one alias in its `modules/system/aliases.nix`,
  and run `_doctor_hm` with `HM=<scratch>/hm-clone` → ✗ "not applied" (the clone goes under PENDING
  DELETIONS; never edit the real `modules/`).
- Docs: `docs/manual-setup.md` one row ("hm applied and pushed | all | checked"); `README.md` where
  it says `re && doctor`.
- Commit: `feat(doctor): check hm drift`.

### 13. `doctor <host>`: run it on another machine

- `doctor work` (any ssh host): `ssh -o BatchMode=yes -o ConnectTimeout=10 "$host" true` first
  ("doctor: $host unreachable", return 1, like `btreset`); then
  `ssh -o BatchMode=yes "$host" "zsh -lc 'source \"\$HM/scripts/source.sh\" && doctor'"`and return
  its status. More than one argument or a flag → usage, return 2. A remote without`doctor` → say
  "pull hm on $host".
- Locked keychain: `_doctor_locked` is true on a Mac when `$SSH_CONNECTION` is set and
  `security show-keychain-info ~/Library/Keychains/login.keychain-db` fails. When a
  keychain-backed check fails and `_doctor_locked` is true, print ▲ "<check>: can't tell (keychain
  locked over ssh)" instead of ✗: gh login, signing-key registration (it goes through `gh api`),
  Claude login. No other check changes.
- Tests: `SSH_CONNECTION` set and `security`, `gh` stubbed to fail → those three print ▲ and
  `_issues` stays 0; with `SSH_CONNECTION` unset the same failures are ✗. `doctor a b` → 2. `ssh`
  stubbed: unreachable → 1; reachable → the remote status comes back.
- Verify live, read-only: `doctor work` runs the iMac's own (old, `c2ef82d`) doctor and prints its
  output. The new lines show there only after Darren pulls hm on the iMac (morning note; function
  edits need no rebuild).
- Docs: doctor header comment (usage), `README.md` one line, `CLAUDE.md` "Shell Functions" one line.
- Commit: `feat(doctor): run on another machine over ssh`.

### 14. Unused commands: report only

No code change. For `git-init` (and its alias `gi`), `gloc`, `sync-local`, `sync-cloud`, `pull`:

- Callers: word-grep in this repo (functions, modules, configs, docs, README, `travel.sh`),
  `~/Documents/dev/claude-config`, `~/.config/claude/skills` (deployed, includes 42admin),
  `~/.config/alfred/Alfred.alfredpreferences`. For `pull`, count only command position (it is also
  a git verb, a `travel.sh` function and `ft pull`).
- Interactive use: count and last date in `~/.local/state/zsh/history`
  (`^: [0-9]+:[0-9]+;<cmd>( |$)`, and after `&&` / `;`). Planning counts are in the facts section;
  the iMac's history is out of reach (say so).
- What replaces each: `/scaffold` for `git-init`; `tokei` on a clone for `gloc`; the `dbx-*`
  commands are Dropbox only, `sync-*` are iCloud only; `gcl` and `travel.sh`'s own `pull`.
- Verdict each: keep, park (`INSTALL_TAG=()`, the repo's "disabled is not deleted" rule), or
  delete; one line of reason.
- Output: the table in your report, and one item in `.claude/todo.md` ("Unused commands … needs
  Darren: verdicts") holding the same table.
- Commit: `docs(todo): record the unused-command verdicts`.

### 15. Close out the mandatory part

- `.claude/todo.md`: tick or add what this lane changed (reword the "Manual pass by Darren" item:
  the framework now has tests and a naming rule; doctor is split per area). `.claude/lessons.md`:
  only non-obvious things actually hit (for example the sandbox rule for testing `tidy`).
- This file: set Status to `done (steps 0–15; 16–18 optional: <state>; 19 waits on L9)`.
- Commit: `docs(todo): close the overnight hm lane`.

### 16. Optional (proposed, not asked): `-h` / `--help` from the header comment

- In `_ui.sh`: `_help <command> "$@"` returns 1 unless the first argument is `-h` or `--help`; else
  it prints the comment block directly above `<command>() {` in `${functions_source[<command>]}`
  (when that block is empty: the file's first comment block), without the leading `#` and the
  `# ───` rule lines, and returns 0. First line of every public command, identical everywhere
  (`$0` is the function name in zsh): `_help "$0" "$@" && return 0`.
- Give a two-to-four line header (what it does, usage) to the commands that have none (`pull`,
  `git-init`, `gloc`, `search`, `run`, `sync-local`, `sync-cloud`, `work`, …). Check the commands
  that pass their arguments on (`lman`, `run`, `ccr`, `vcompress`): `-h` first must be ours.
- Tests: every command in the load tables answers `--help` with text and status 0 inside the
  sandbox, with `PATH` emptied to the whitelist dir (proves the line comes before any side effect).
- Commit: `feat(ui): answer -h and --help from the header comment`. Morning veto = `git revert`.

### 17. Optional: one keep-latest helper

- In `_ui.sh`: `_keep_latest <n> <file>…` deletes all but the `<n>` newest by mtime with `/bin/rm`,
  printing `pruned : <name>` each. Callers: `anki-backup.sh:45` and `logbook-backup.sh:59–66`
  (two kinds). Read how each handles `--dry-run` first and keep that behavior exactly.
- Tests: a sandbox dir with four files of distinct mtimes (`touch -t`) → the two newest stay; zero
  or one file → nothing deleted; names with spaces.
- This is the code that prunes real backups in Dropbox: verify the callers with `--dry-run` only,
  never a real run tonight. Any doubt → skip the step and say so.
- Commit: `refactor(backup): share the keep-latest prune`.

### 18. Optional, lowest value: one flag parser

- In `_ui.sh`: `_flags <usage> <var>=<--long>[,<-s>]… -- "$@"` sets each named variable (declared
  `local …=false` by the caller) to `true`; an unknown argument prints `usage: <usage>` on stderr
  and returns 2. Callers: `tidy`, `archive`, `upgrade`, `backup`, `anki-backup`, `logbook-backup`.
- Do it only if every caller gets shorter and their usage tests (steps 6, 7) pass unchanged;
  otherwise skip and say why.
- Commit: `refactor(ui): share the flag parser`.

### 19. Final, waits on lane L9: Hetzner status flags

Precondition: L9 has built `status-get` in `~/Documents/dev/server-infra/scripts/status/`. Read its
script, its tests and its notes for (a) the exact line format of `status-get --flags` and (b) where
it is installed on the server. Not there yet → do nothing and report `WAITING ON L9`; steps 0–18 do
not depend on this one.

- In `_doctor_server_probe`, one more block: find `status-get` (`command -v`, then L9's install
  path, since a non-interactive `ssh … sh -s` has a short PATH); when found, print each line of
  `status-get --flags 2> /dev/null` prefixed with `flag`. Not found → print nothing: doctor then
  looks exactly as before (this is the state until Darren deploys the timer).
- In `_doctor_server_report`: `flag …` lines → one ✗ "hetzner status: N check(s) not ok" with each
  line as an item, counted once; when every line is at L9's warn level, ▲ and not counted. Lines
  are printed as L9 wrote them (no reformatting).
- Same round trip, no second ssh. Works locally on Hetzner too (step 10).
- Tests: the report with no flag lines (unchanged output), with fail-level lines, with warn-only
  lines; the probe run locally with a `status-get` stub on PATH and with none.
- If a flag repeats a line doctor already prints (reboot, disk), keep both tonight and note it as
  a follow-up.
- Commit: `feat(doctor): show hetzner status flags`.

## Defaults taken in this plan (reversible, list them in the report)

- Drift is judged by comparing store paths (exact, nothing waits on a rebuild); a stamp written at
  activation was rejected (needs nix changes and a rebuild, and can record a commit that landed
  during the build), and so was dating by the generation link alone (a rebuild that changes nothing
  keeps the old date).
- The system half is a ▲ hint by date and path, not ✗.
- A pending reboot is a ▲ hint everywhere, including Hetzner (today it counts as a problem).
- Mac reboot signals: an update with `Action: restart`, or 14 days of uptime.
- `doctor` returns 1 when it counted a problem.
- `doctor <host>` takes any ssh host and runs without unlocking the keychain; the three
  keychain-backed checks become ▲ there.
- On Linux: no Claude check; on ft gh needs only darrenkuro; on Hetzner no GitHub checks.
- Helpers are hoisted and prefixed (`_tidy_…`), not `unfunction`ed after the run.
- Shared helpers go into `_ui.sh`, not a new file (a new file needs a rebuild to load).

## For the morning report

- No step needs `re` or `sure`: no drvPath changed. The other machines get the new functions with a
  pull (`hmpll`) on the iMac, Hetzner and ft; `doctor work` shows the new output only after that.
- `~<TAB>` works in new shells; shells open since before step 4 keep the old function.
- After the next `sure`, `doctor` should still say "hm applied (applied by sure)". If it says "not
  applied" while a rebuild changes nothing, the assumption in step 12 is wrong: write a lesson.
- The unused-command verdicts (step 14) and the optional steps 16–18 (one commit each, veto by
  revert) wait for Darren.
- Step 19 shows nothing until the status timer is deployed on Hetzner (§ 8, Darren's go).

## Report (≤ 300 words, per the subagent rules)

Per step: commit hash, files, gate result (tests N passed / M failed / K skipped; drvPaths equal to
baseline yes/no). Then BLOCKED, DEFAULTS TAKEN, PENDING DELETIONS (the stage dir, the scratch
clone of step 12, the doctor before/after files).

## Run log

Gate per step: `zsh -n`, `tests/functions.zsh`, and the six drvPaths equal to the step-0 baseline (all six
equal after every step). Step 3 on: `scripts/check.sh`, all green from step 6 (steps 3–5 failed only on the
two known `archive.sh` SC2329 notes, cleared in step 6).

- [x] step 0: Preflight, baseline, plan committed — `94a4c33`
- [x] step 1: `tests/functions.zsh` — `92df76d` (4 passed)
- [x] step 2: `.shellcheckrc`, findings cleared — `da32096`
- [x] step 3: `scripts/check.sh` + docs — `6600574` (`tests/*.zsh` also in `zsh_only`: shellcheck cannot parse zsh)
- [x] step 4: `_tilde` → `_tildify` — `717974f` (5 passed; new shell: `_tilde` autoloads from zsh's functions)
- [x] step 5: `gloc` helper namespaced — `8b38722` (8 passed)
- [x] step 6: `archive` helpers hoisted — `583454f` (9 passed, `check.sh` all green)
- [x] step 7: `tidy` helpers hoisted — `cb88376` (13 passed; real-home `tidy --dry-run` output identical before and after)
- [x] review fixes: R1+R5 `cf8e1e7`, R2 `0c72b86`, R3 `2b25466` (14 passed), R4 `96b6040` (mutations caught: a nested
      helper, an absolute `/usr/bin/killall` in `tidy.sh`)
- [x] step 8: `doctor` split per area — `4d23c29` (14 passed; output identical to before, no global created)
- [x] step 9: ✗ via `_doctor_bad`, `doctor` returns 1 — `406112b` (15 passed)
- [x] step 10: Linux subset — `b5b46d3` (17 passed; simulated ft/hetzner on the Mac only, no real Linux run). Also: a
      failed unit no longer shows "no failed units" in the summary
- [x] step 11: pending-reboot hint — `5913d4f` (18 passed; hetzner's reboot moved to ▲, this Mac now "all checks passed")
- [x] step 12: hm drift — `74adc44` (21 passed; live: ● clean, ● applied, ▲ `c2783d6`; second run 2 s; scratch clone
      with one alias changed → ✗ not applied)
- [x] step 13: `doctor <host>` — `0b9e2ef` (23 passed; `doctor work` ran the iMac's old doctor)
- [x] step 14: unused-command verdicts in `.claude/todo.md` — `d503446`
- [x] step 15: close-out (todo, lessons, this log)
- [x] review round 1 (8–15) fixed: R6 `5f6d692`, R7 `a903852`, R8+R9 `57bc758` (25 passed; `check.sh` all green, six
      drvPaths unchanged; R10 left for Darren)
- [x] step 16: `-h`/`--help` from the header comment — `447e9ed` (27 passed; headers added to pull, git-init, gloc,
      search, run, claude-usage, work, sync-local/-cloud usage; `doctor --help` now 0, its usage test uses `--bogus`)
- [x] step 17: `_keep_latest` — `637c904` (29 passed; the old callers pass the same sandbox prune test; real
      `anki-backup --dry-run` / `logbook-backup -n` only)
- [x] step 18: `_flags` — `773b5f2` (31 passed; every caller shorter; usage lines unchanged; real `archive -n` and
      `tidy -n --ds-store` output identical before and after; `upgrade` now rejects extra arguments)
- [x] step 19 + server-infra § A6 callers (2026-12-23; every gate `scripts/check.sh` all green, six drvPaths equal to
      the `a634995` baseline; each pushed). `_status_put` in `_ui.sh` — `075ded2` (32 passed); `anki-backup` wrapper —
      `318d6db` (pushed with `backup_prune` failing when run from the repo root: the pre-existing bug below); fix
      `anki-backup`/`anki-restore` picking a file from the cwd when no backup exists — `89dacdb` (33 passed);
      `logbook-backup` wrapper — `758915a`; `backup` summary — `bcb8171`; `doctor` status flags — `0bf8893` (34 passed).
      Tests stub `ssh` (a global stub records and fails), mutations caught for each piece. Live, read-only:
      `_doctor_hetzner` from the stage prints exactly what it did before (no `status-get` on the box yet). Not added:
      the § A6 `ControlMaster` entry for `hetzner` in `modules/apps/ssh.nix` (a shared master opened without `-A`
      silently drops agent forwarding for a later `ssh -A hetzner`; it is a nix change needing `re`): for Darren.
      Follow-up: once the timer runs, a status flag can repeat doctor's own disk or reboot line (both kept for now).

## Review: steps 0–7 (round 1)

Reviewed `94a4c33..c9fb873` on 2026-12-23. Verdict: nothing blocking; 5 steps PASS, 3 PASS with low findings
(R1–R4), plus one nit on the Run log (R5). No high or medium finding.

Checked by running, not by reading the log:

- `scripts/check.sh` all green (21 s; `--fast` 2 s; from another directory; `--bogus` exits 2).
  `zsh -f tests/functions.zsh`: 13 passed, 0 failed, 0 skipped; no `hm-tests.*` / `hm-check.*` left in `$TMPDIR`.
- The six drvPaths at `c9fb873` equal the ones evaluated at `3f5298f` (own eval of both revs): no file nix reads
  changed.
- `tidy.sh` before and after `cb88376`, with the seven names rewritten and indentation stripped, differ only in
  comments: a pure move. Same for `archive.sh` (`583454f`). No old helper name is left in the repo.
- Mutation runs on a staged copy, each caught by the test meant for it: `_tilde` defined again (no_shadow,
  helper_names), a nested function and a global in `archive` (archive), a global in `tidy` (tidy_leak),
  `_tidy_in_use` always false (tidy_dry_run), the `/nix/store` refusal broken (tidy_real_run), the gloc helper
  renamed (helper_names, gloc_repo_url), a `_span` boundary moved (span).
- New interactive shell: `_tilde` is zsh's autoload function, `_tildify` comes from `_ui.sh`; none of our 57
  functions has a namesake in the interactive `$fpath` (10 dirs) either.
- The tidy sandbox is airtight for today's `tidy.sh`: every `/bin/rm` argument sits under `$HOME`, the one path
  outside it (`/Library/Developer/CoreSimulator/Caches/dyld`) is behind the `xcrun` stub, and no env var feeds a
  delete.
- Commits: house format, no body or trailer, author darrenkuro, one step each, `origin/main` level.
  `functions/git-init.sh` fails `dprint check` at line 36, as it did at `3f5298f` (not this lane's line).

Not checked: the test file on Linux (ft, Hetzner). Read through, nothing at the top level of `functions/*.sh` runs
a command, so the four `load` cases should behave the same there.

Per step:

- **Step 0** (`94a4c33`): PASS.
- **Step 1** (`92df76d`): PASS.
- **Step 2** (`da32096`): PASS, one nit. `pull`, `run`, `git-init` and the `doctor` quoting behave as before; the
  three rc-wide and four inline disables are justified.
  - **R1** (nit) `travel.sh:28`: the reason says the parent is "/tmp or ~", but for the installed kit it is
    `~/.local/share`. Fix, comment only:
    `# shellcheck disable=SC2174  # only the last dir needs 700: its parents (/tmp, ~/.local/share) keep the default mode`
- **Step 3** (`6600574`): PASS, one low finding. Steps 3–5 were committed with the gate red on the two
  `archive.sh` SC2329 notes; the plan allowed it and the log says so.
  - **R2** (low) `scripts/check.sh:73-74`: `git status --porcelain` shows a new directory as one `?? dir/` line,
    so an untracked `.nix` file inside a new directory (a new `modules/services/<name>/`) gets no warning. Fix:
    `git status --porcelain -uall` in both calls.
- **Step 4** (`717974f`): PASS. 15 places renamed, comment at the definition, test renamed, no-shadow test added.
- **Step 5** (`8b38722`): PASS.
- **Step 6** (`583454f`): PASS. shellcheck 0.11.0 no longer reports SC2329, so no disable was needed.
- **Step 7** (`cb88376`): PASS, two low findings.
  - **R3** (low) `CLAUDE.md:70` says `tests/functions.zsh` enforces "never defined inside a command", but only
    the names are checked everywhere; a nested definition is caught for `gloc`, `archive` and `tidy` alone (their
    leak tests). One in `doctor` or `upgrade` would pass. Fix: add this test after `test_helper_names`
    (`tests/functions.zsh:230`); tried: passes on `c9fb873`, fails on a copy with a nested helper and on the old
    `tidy.sh`.

    ```zsh
    # No function is defined inside another: every definition in functions/*.sh starts in column 0
    test_no_nested_functions() {
        setopt localoptions extendedglob
        local f line
        local -a bad
        for f in "$ROOT"/functions/*.sh; do
            for line in "${(@f)$(<$f)}"; do
                [[ $line == [[:space:]]##(function[[:space:]]##|)[A-Za-z_][A-Za-z0-9_-]#[[:space:]]#\(\)[[:space:]]#\{* ]] &&
                    bad+=("${f:t}: ${line##[[:space:]]##}")
            done
        done
        eq "${(F)bad}" "" "functions defined inside a function"
    }
    ```
  - **R4** (low) `tests/functions.zsh:289-309`: the comment says anything unstubbed is "not found, never the real
    thing". That holds for PATH lookups only: a command called by absolute path runs for real, and
    `scripts/check.sh` runs `tidy` on every commit. Safe today (only `/bin/rm`); a later `tidy` edit that adds
    one would run before anyone reviews it. Fix: say "by name" in the comment and add to `tidy_guard`, after the
    stub loop (`tests/functions.zsh:306`); tried: leaves nothing on today's file.

    ```zsh
    # the seal covers PATH lookups only: tidy.sh may name no absolute path but these
    local -a abs=(${(u)${(f)"$(grep -oE '(^|[[:space:]])/[a-z]+/[A-Za-z0-9/._-]+' "$ROOT/functions/tidy.sh")"}//[[:space:]]/})
    abs=(${abs:#(/bin/rm|/dev/null|/nix/store)})
    ((${#abs})) && { print "guard: tidy.sh names ${abs[*]}"; exit 99; }
    ```
- **Run log** (`c9fb873`):
  - **R5** (nit) lines 541–556: `- 0. [x] …` was reflowed by dprint into an empty bullet holding a numbered list.
    Fix: write each entry as `- [x] step 0: …` (a task-list item, stable under dprint).

BLOCKED: none. PENDING DELETIONS (reviewer's, all in the session scratchpad): `mut-tilde`, `mut-archnest`,
`mut-archglobal`, `mut-tidyglobal`, `mut-tidyinuse`, `mut-tidynix`, `mut-glocname`, `mut-spanb`, `tidy.old`,
`tidy.new`, `o.s`, `n.s`, `drv.txt`, `git-init.base.sh`, `nested.zsh`.

## Review: steps 8–15 (round 1)

Reviewed `7881c18..0fed61e` on 2026-12-23 (review fixes R1–R5, steps 8–15). Verdict: nothing blocking; one medium
finding in the drift check (R6, a false negative that the plan's own wording asked for), one low (R7), two nits
(R8, R9), one note for Darren (R10). Both fixes and both new tests below were tried on a staged copy.

Checked by running:

- `scripts/check.sh --fast` all green (3.5 s). `zsh -f tests/functions.zsh`: 23 passed, 0 failed, 0 skipped; no
  `hm-tests.*` left in `$TMPDIR`; the harness points `XDG_CACHE_HOME` into the sandbox, so the tests never touch the
  real `~/.cache/hm`. The full `check.sh` (six nix evals) was not run.
- `doctor` once, with `warn_create_global`: exit 0, 18.4 s (first run after a commit, one eval), nothing created
  globally. ● repo clean, ● applied, ▲ `c2783d6`, ▲ hetzner reboot pending (dbus, libc6, linux-base), "all checks
  passed". The cache was re-keyed from `74adc44…` to `0fed61e…`. Its outPath (`…49a6lxjy…`) is the step-0 baseline
  of `homeConfigurations.mac`, so that config is unchanged; the other five were not evaluated again.
- Step 8 is a pure move: `doctor.sh` at `c9fb873` and `4d23c29` with indentation stripped differ only in the
  function wrappers, `_doctor_key_path`, the call list and `local _f`.
- Read-only ssh: the iMac is still at `c2ef82d`, clean, no `~/.cache/hm`; hetzner at `ea1ddc1`, no `~/.cache/hm`.
  On hetzner `zsh -lc` sets `HM`, `HM_TAG=LINUX`, `HM_PROFILE=SERVER`, `HM_NAME=HETZNER`; `nix jq git gh stat
  readlink cksum awk timeout` are on PATH; `user.signingKey` is set; the `current-home` link exists and
  `stat -c %Y` reads it; `origin` is HTTPS to a public repo, so the fetch needs no credential.
- Step 14 counts reproduced from the history file: `gi` 8 (last 2026-09-28), `pull` 3 (last 2026-02-02),
  `git-init`, `gloc`, `sync-local`, `sync-cloud` 0; no caller beyond the ones in the table.
- Commits: house format, no body, author and committer darrenkuro, `main` level with `origin/main`; `dprint check`
  clean on every changed file dprint covers.

Linux paths, by reading (ft: hm, gh, key, disk, wakatime, reboot; hetzner: hm, key file, server): no macOS-only
command is reachable. `security` sits behind `HM_TAG = MAC` in `_doctor_locked`; `/usr/bin/stat -f`, `date -r`,
`defaults`, `plutil`, `launchctl`, `bioutil`, `pgrep -xq`, `softwareupdate`, `sysctl` are all in Mac-only parts;
`_doctor_mtime` uses `stat -c %Y` on Linux. Not checked: a real run on ft or hetzner, and `nix eval` on hetzner
(Determinate Nix 3.23; a failure there is a ▲, not a ✗). The Linux branches of `_doctor_reboot`, `_doctor_disk` and
`_doctor_mtime` have no test (the todo item "run `doctor` on ft and hetzner once" covers them).

Per step:

- **Review fixes R1–R5** (`cf8e1e7`, `0c72b86`, `2b25466`, `96b6040`): PASS, applied as written.
- **Step 8** (`4d23c29`): PASS.
- **Step 9** (`406112b`): PASS. No `_skip` is left in `doctor.sh`; `_issues` changes in `_doctor_bad` only; the
  return code is 1 with a count, 0 without, 2 on usage.
- **Step 10** (`b5b46d3`): PASS, one nit. The part list per machine matches the plan's table (and the test). The
  implementer's summary fix is right: a failed unit no longer prints "no failed units" beside it.
  - **R9** (nit) `functions/doctor.sh:331,340`: on ft the two fix lines say `pbcopy < <key>`, a macOS command. Fix:
    after line 320 add `local _show="pbcopy < $_key"` and `[ "$HM_TAG" = LINUX ] && _show="cat $_key"`, and write
    `($_show)` in place of `(pbcopy < $_key)` in both lines.
- **Step 11** (`5913d4f`): PASS. Hints are ▲ and never counted, on the Mac, on ft and in the server report.
- **Step 12** (`74adc44`): one medium, one low, one nit. The store-path comparison and the cache are sound: the key
  (HEAD plus the checksum of `git diff HEAD`) covers everything the flake reads (tracked files, staged new files;
  a binary edit changes the diff's `index` line), every input is locked, and an interrupted eval leaves only the
  key. Cost: one eval of about 4 s after every commit (docs-only ones too), one fetch per run.
  - **R6** (medium) `functions/doctor.sh:155`: the `return 0` after "applied by sure" skips `_doctor_hm_system`.
    After a `sure`, a commit that touches only the system half (a cask in `darwin.nix`) changes neither home
    generation, so doctor says ● "applied by sure" and nothing else until the next `re`: the one moment the hint
    is needed. Step 12 item 3 asked for this ("only when the darwin attr was not needed or did not settle it"),
    so it is the plan's mistake, not the implementer's. Fix: delete line 155 (line 168 already returns 0). Add
    this test after `test_doctor_hm_system`; it fails on `0fed61e` and passes with the fix:

    ```zsh
    # After a sure, a commit that only touches the system half still gets its hint
    test_doctor_hm_sure_hint() {
        mac_only
        jq() { :; }
        load_one doctor.sh
        hm_repo hmh
        /bin/rm -f $SANDBOX/nix.fail # left behind by test_doctor_hm_applied
        hm_nix
        local r=$SANDBOX/hmh/repo link=$SANDBOX/hmh/current-home sys=$SANDBOX/hmh/system out
        ln -s /nix/store/ddd-home $link
        ln -s system-1-link $sys
        touch -h -t 202001010000 $sys
        print -n /nix/store/hhh-home > $SANDBOX/nix.home
        print -n /nix/store/ddd-home > $SANDBOX/nix.darwin
        print d > $r/darwin.nix && g -C $r add darwin.nix && g -C $r commit -qm "add a cask"
        HM_NAME=MAC
        out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
        has "$out" "● hm applied (applied by sure)"
        has "$out" "▲ 1 commit(s) since the last sure (2020-01-01) touch the system half"
        has "$out" "n=0"
    }
    ```
  - **R7** (low) `functions/doctor.sh:114`: when the fetch fails (offline) and nothing was behind at the last
    fetch, the line reads ● "hm repo (clean, pushed, up to date)" with no sign that it could not look. Fix, line
    114: `_done "hm repo (clean, pushed, up to date${_stale:+ as of the last fetch})"`. Test, after
    `test_doctor_hm_repo`; fails on `0fed61e`, passes with the fix:

    ```zsh
    # A failed fetch never reads as plain "up to date"
    test_doctor_hm_repo_offline() {
        jq() { :; }
        load_one doctor.sh
        hm_repo hmo
        mv "$SANDBOX/hmo/origin.git" "$SANDBOX/hmo/gone.git"
        has "$(hm_doc _doctor_hm_repo $SANDBOX/hmo/repo)" "● hm repo (clean, pushed, up to date as of the last fetch)"
    }
    ```
  - **R8** (nit) `functions/doctor.sh:199`: `date -r <epoch>` is BSD only (GNU `date -r` wants a file), and this
    file already pins `/usr/bin/stat` because a Nix GNU tool can come first on PATH (GNU `sed` does). Fix:
    `/bin/date -r "$_since" +%Y-%m-%d`.
  - Not a finding, to watch: the ▲ system hint clears only if `sure` rewrites the `/nix/var/nix/profiles/system`
    link even when the system did not change. After the next `sure`, the `c2783d6` line should be gone; if it
    stays, write a lesson.
- **Step 13** (`0b9e2ef`): PASS, one note. The wrapper is two ssh calls and writes nothing; a host starting with
  `-` is refused as a flag (no ssh option injection); 127 becomes "pull hm on <host>".
  - **R10** (note, Darren's call; default: accept) once hm is pulled on a remote, `doctor <host>` runs the full
    doctor there, which is not write-free: `git fetch` in that machine's hm repo, the cache files
    `~/.cache/hm/doctor-want-<machine>` and `.err`, and one `nix eval` per new key (it copies the flake source
    into that machine's store). The same happens locally; it follows from step 12 running on every machine. The
    overnight run itself wrote nothing on the iMac or hetzner (both still run the old doctor).
- **Step 14** (`d503446`): PASS. Report only, no code change; the verdicts wait for Darren.
- **Step 15** (`0fed61e`): PASS. Status line, todo items and the two lessons match what happened.

BLOCKED: none. PENDING DELETIONS (reviewer's, all in the session scratchpad): `d8.old`, `d8.new`, `doctor.out`,
`doctor.err`, and the directory `rv/` (a staged copy of `functions`, `scripts`, `tests`, plus `extra.zsh`,
`extra2.zsh`, `doctor.fixed.sh`, `review.md`).

## Review: steps 16–18 (round 1)

Reviewed `447e9ed`, `637c904`, `773b5f2` on 2026-12-23. Verdict: nothing blocking, nothing to revert; all three
steps PASS with low findings (R11, R12, R14) and one nit (R13). No high or medium finding. Every fix and test below
was tried on a staged copy (31 passed with all of them applied; shellcheck and `dprint check` clean on `_ui.sh` and
`ccr.sh`). The snippets below lost their indentation to dprint: the tried files, indented as they go in, are
`functions/_ui.sh`, `functions/ccr.sh` and `tests/functions.zsh` under
`/private/tmp/claude-501/s/843852039959/scratchpad/rv3/fix/` (until that scratchpad is cleared).

Checked by running:

- `scripts/check.sh` at `cb291d5`: all green, 31 passed, 0 failed, 0 skipped; no `hm-tests.*` / `hm-check.*` left in
  `$TMPDIR`. The six drvPaths equal the ones evaluated at `8b4924b` (the commit before step 16): nothing built
  changed. (`8871600`, a lock bump made later by a rebuild, moves them; not this lane's.)
- Commits: house format, no body or trailer, author and committer darrenkuro, on `origin/main`. `dprint check` is
  clean on the changed files it covers (`git-init.sh` line 36 fails as before, not this lane's line).
- `_help`, in `zsh -f` with `nounset`, `errexit`, `errreturn`, `shwordsplit`, `ksharrays`, `warncreateglobal`,
  `noglob`, `globsubst`, `extendedglob`: same text, status 0 with `-h`/`--help` first, 1 otherwise. Only the first
  argument counts: `cmd -- -h`, `cmd x -h`, `-help`, `--help=1`, `-H` all reach the command. It reads no stdin,
  touches no caller variable (`line`, `file`, `block`), and uses builtins only. A function with no source file, or
  whose file is gone, answers "<name>: no header comment found" with status 0.
- All 29 commands' help text read against their code: the nine new headers (`pull`, `git-init`, `gloc`, `search`,
  `run`, `work`, `claude-usage`, `sync-local`, `sync-cloud`) say what the code does. All 29 public definitions have
  the line; the two without it are in the parked `icon.sh`.
- `_flags`, same option set: flags set, `usage:` on stderr, status 2 for `--`, `""`, a prefix (`--dry`), a bundle
  (`-nn`), `--deep=1`, `-n --deep` as one word, a glob (`*`, `-?`), a spec-shaped argument. Its `_fl_` locals do not
  hide a caller's `usage`, `arg` or `spec`. No caller still uses the `arg` it no longer declares (`backup` kept it).
  Live functions: `tidy`, `archive`, `backup`, `anki-backup`, `logbook-backup` and `upgrade` with `-n junk` print
  their old usage line and return 2 before anything else runs.
- `_keep_latest` against the old inline loop on the same four files: same lines, same files left, also with equal
  mtimes, a name starting with `-`, and under `nounset`, `errexit`, `pipefail`, `shwordsplit`, `ksharrays`. Real
  `anki-backup --dry-run` and `logbook-backup -n`: plan printed, nothing copied, status 0.
- Mutations on staged copies, each caught: the `_help` line removed or moved to the second line (help); fallback
  removed (help, help_text); rule lines kept, any-position `-h` (help_text); `_keep_latest` without its guard, off
  by one, oldest first, by name (keep_latest, backup_prune); a caller's prune removed or keeping 3 (backup_prune);
  `_flags` without the comma case, returning 1, matching a prefix (flags; also archive, tidy_usage,
  flags_callers). Five survived: see R11 and R14.

The defaults taken:

- **`upgrade` rejects extra arguments**: accept. Before, only `$1` was read, so `upgrade -n junk` was a dry run and
  `upgrade "" x` a real one; both are now usage errors (2), before any side effect. Nothing in the repo, the
  aliases or the claude-config skills calls it with arguments.
- **Globs without `(N)`**: accept (`logbook-backup.sh` is parsed as bash by shellcheck and dprint, so `(N)` cannot
  go there). One difference, not reachable today: the old loop expanded the glob inside a pipeline, so no match
  printed "no matches found" and the function went on; now the glob is an argument, and no match aborts the
  function and its callers (`backup` would stop without its summary). All three globs follow a `cp` or `mv` that
  has just created a match.
- **First-comment-block fallback**: accept. It is used by `tsync` and the three `dbx-*` only, and both files open
  with the block that documents exactly those commands. `upgrade` does not use it (its header sits right above).
  Nothing checks that it stays this way: R11.

Per step:

- **Step 16** (`447e9ed`): PASS, one low finding. `doctor --help` is now 0 with the header (was usage, 2), as the
  log says; pass-through commands (`search -h`, `awake -h`, `tsync -h`, `dbx-status -h`, `vcompress -h`) answer
  with our header where they used to hand `-h` on, as the plan asked.
  - **R11** (low) `tests/functions.zsh:145-155`: `test_help` proves that some text comes out, not whose. A command
    added without a header (or one whose header gets a blank line under it) silently answers with its file's first
    block, which in `work.sh`, `gloc.sh`, `tidy.sh` or `archive.sh` is a helper's comment; mutations
    "`work`'s header deleted" and "blank line above `pull() {`" pass. Fix, three parts. (a) line 145:
    `local c flag text first line above`. (b) after line 154, inside the `for flag` loop:

    ```zsh
    [[ $text == *$c* ]] || { print -r -- "$c $flag: the help text never names $c"; exit 1; }
    ```

    and after that loop's `done` (line 155):

    ```zsh
    # only these answer with their file's first block; anywhere else that block is a helper's
    above=""
    for line in "${(@f)$(<${functions_source[$c]})}"; do
        [[ $line == "$c() {"* ]] && break
        above=$line
    done
    [[ $above == \#* || $c == (tsync|dbx-status|dbx-cloud|dbx-local) ]] ||
        { print -r -- "$c: no comment right above its definition"; exit 1; }
    ```

    (c) the name check fails on `ccr` alone, whose help shows `$1` and `$@` but never a usage line: add
    `# ccr <session-id> [claude args…]` as the first line of its header (`functions/ccr.sh:5`, above "Resume a
    Claude Code session…"). With the three parts both mutations fail in `help`.
- **Step 17** (`637c904`): PASS, one low finding, one nit. Both callers return on `--dry-run` before the prune, as
  before; the order of the "pruned" lines is unchanged (db, then files).
  - **R12** (low) `functions/_ui.sh:46-48`: the count is not checked, and an empty or negative one deletes every
    file given: `_keep_latest "" a b c d` and `_keep_latest -1 …` pruned all four in the scratch dir (`[ 4 -gt "" ]`
    is true in zsh, then `tail -n +1`). Both callers pass a literal `2`, so nothing is wrong today; a later caller
    passing an unset variable would empty a Dropbox backup folder. Fix, after the `shift` on line 47:

    ```zsh
    # an empty or negative count would make tail list, and the loop delete, every file
    if ! [ "$n" -ge 1 ] 2> /dev/null; then
        echo "_keep_latest: the count must be 1 or more, got '$n'" >&2
        return 2
    fi
    ```

    (refuses `""`, `0`, `00`, `-1`, `x`, `1+1`; `2` and `1` pass). Test, replacing `tests/functions.zsh:565`:

    ```zsh
    eq "$(_keep_latest 1)" "" "no file"
    local bad
    for bad in "" 0 -1 x; do
        _keep_latest "$bad" "$d"/* 2> /dev/null
        eq "$?" 2 "count '$bad' refused"
    done
    ```

    It fails on `773b5f2` ("count '' refused", after pruning `c 3` and `d 4` in the sandbox) and passes with the fix.
  - **R13** (nit) `functions/_ui.sh:49`: `ls -t` lists a directory's contents, so a directory among the arguments
    yields "pruned : <dir>:" and "pruned : <inner name>" lines and an `rm -f` of that bare inner name in the current
    directory. Same in the old loops, and no directory matches the three globs. Fix: `command ls -td -- "$@"`.
    With `-d`, a call with no file lists only `.`, so the cwd can no longer be pruned either.
  - Not a finding, for Darren: `~/Library/CloudStorage/Dropbox/_backup/claude/logbook/` holds
    `logbook-20261220T153100Z.db` beside today's `logbook-2026-12-23.db` (a real run at 13:40). The prune glob
    `logbook-[0-9]*.db` matches both, so the next day's run deletes the 2026-12-20 snapshot as the third newest.
    The glob is the old one, unchanged by this step; `files-*.tgz` there is not matched.
- **Step 18** (`773b5f2`): PASS, one low finding. Every caller is shorter, the usage tests of steps 6 and 7 pass
  unchanged, `backup` still hands `--dry-run` on.
  - **R14** (low, the one most worth applying) `functions/_ui.sh:63-66`: the spec ties a flag to a variable by
    name, and a misspelled name is accepted: `eval` sets a new global and the caller's `dry_run` stays `false`, so
    `-n` runs for real. Before this step the assignment sat in the same `case` and could not drift. Mutations
    `dry=--dry-run,-n` in `logbook-backup.sh` and in `upgrade.sh`, `dee=--deep` in `archive.sh` and
    `ds=--ds-store` in `tidy.sh` all pass the 31 tests (the same typo in `tidy -n`, `archive -n`, `anki-backup`
    and `backup` is caught). Fix: refuse a spec whose variable the caller did not declare, at the top of the
    `while` loop on line 63:

    ```zsh
    # a misspelled name would leave the caller's variable false: -n would run for real
    if ! eval "[ -n \"\${${1%%=*}+set}\" ]"; then
        echo "_flags: ${1%%=*} is not declared by the caller" >&2
        return 2
    fi
    ```

    Every run of the command then stops with that line, so `test_flags_callers` (which compares the whole stderr)
    catches all four mutations with no change. Test for `_flags` itself, after `tests/functions.zsh:513`:

    ```zsh
    err=$(_flags "x" a=-a nope=-n -- -a 2>&1)
    eq "$?" 2 "undeclared variable refused"
    eq "$err" "_flags: nope is not declared by the caller" "undeclared variable message"
    ```

    Fails on `773b5f2` (status 0), passes with the fix; safe under `nounset`.
  - Not findings: a call without the `--` separator prints zsh's `shift` error and returns 0 (all six callers have
    it); dropping the `,-n` short form from a spec is not caught by any test (it fails toward a usage error).

BLOCKED: none. PENDING DELETIONS (reviewer's, all in the session scratchpad
`/private/tmp/claude-501/s/843852039959/scratchpad`): the directory `rv3/` (staged copy `functions`, `scripts`,
`tests`, `.shellcheckrc`; `fix/`, `newtests-old/`, `mut/` with 36 mutated copies, `w/`, `home/`; the scripts
`helpall.zsh`, `help1.zsh`, `grep1.sh`, `drv.sh`, `mut.sh`, `mut2.sh`, `exp_flags.zsh`, `exp_keep.zsh`,
`exp_help.zsh`, `live.zsh`; `check.out`, `drv.base`, `drv.head`, `review-16-18.md`).

### Fix log (round 1, 2026-12-23)

All four findings applied in the order asked, one commit each, each pushed to `origin/main`: R14 `e966170`, R12
`1f5ef0f`, R11 `6d90f11`, R13 `e1dbf18`. Each hunk is the reviewer's snippet with the indentation of
`rv3/fix/`; after R13 `functions/`, `tests/` and `scripts/` equal that tree.

- Each was first applied to a staged copy and run under `zsh -f`: `tests/functions.zsh` 31 passed, and
  `scripts/check.sh --fast` green there. Then in the repo: `zsh -n` and `dprint check` on the changed files,
  `scripts/check.sh` all green (shellcheck, 31 passed, 0 failed, 0 skipped, nix eval of all six configs).
- The six drvPaths equal the ones evaluated at `d7b779f` (HEAD before the first fix) after every fix.
- Mutations, each caught: R14, `dry=--dry-run,-n` in `logbook-backup.sh` (flags_callers, backup_prune) and a
  direct `_flags` call with a misspelled name (status 2, message); R12, the new test against the unfixed `_ui.sh`
  ("count '' refused": got 0); R11, a blank line above `pull() {` and `work`'s header deleted ("no comment right
  above its definition"), and `ccr.sh` without its new usage line ("the help text never names ccr").
- R13, seen while testing: with `-d` a directory among the arguments is no longer listed into, and a bare file of
  the inner name in the cwd stays, but `rm -f` refuses the directory ("is a directory") and the loop still prints
  "pruned : <dir>". Harmless (no glob matches a directory); left as is.

## Review (round 1): step 19 and the server-infra § A6 callers

2026-12-23, commits `075ded2`, `318d6db`, `89dacdb`, `758915a`, `bcb8171`, `0bf8893`, `f2bb8e4`. Nothing sshed for
real. Run for the review: `scripts/check.sh` all green (shellcheck, 34 passed / 0 failed / 0 skipped, six nix evals;
`git diff a634995` touches only `functions/`, `tests/`, `docs/` and `.claude/`, so no drvPath can move). Mutations on
a scratch copy, each caught by its test: the `PERSONAL` guard in `_status_put` dropped, the dry-run guard in
`logbook-backup` and in `backup` dropped, every flag line read as fail, the `~/.local/bin` fallback pointed
elsewhere, and the pre-fix `anki-backup.sh` / `anki-restore.sh` (from `318d6db`) put back. Author and committer
darrenkuro only, no AI trace, `main` = `origin/main`.

Verdict: **PASS**, two small findings.

- Plan: the probe tries `command -v status-get`, then `$HOME/.local/bin/status-get`, and passes its `--flags`
  lines on verbatim as `flag <line>` (the `timeout 10` is an extra, and a sound one); the report gives one ✗ counted
  once when any line is not `warn`, ▲ uncounted when all are; one round trip; the local server mode uses the same
  probe. All four test cases from § 19 are there.
- Exit codes: each wrapper returns the body's `rc`; `_status_put` always returns 0; `backup` still returns
  `$failed`. A usage error returns from `_flags` before any report; `--help` returns before that.
- Quiet: a missing remote `status-put` ends in "command not found" on ssh's stderr (`/dev/null`); a missing local
  `ssh` is silent too (checked in `zsh -f`: rc 127, no output); no `status-get` → no flag line.
- ssh: `BatchMode=yes` and `ConnectTimeout=5` on every call; see finding 1 for a stall after the connect.
- The cwd fix (`89dacdb`) is right: both call sites collect the glob into an array and run `ls -t --` only when it
  has a file. `test_anki_no_backup` runs from a cwd holding `stray.colpkg`; the old code picks it (anki-backup then
  copies it into the mirror, anki-restore offers to restore it). The other `ls` calls in these files run only where
  a match is certain. Lesson recorded.
- Tests: a global `ssh` stub records and returns 1; each test that needs the call redefines it. Sandbox `HOME`, so
  the probe test's `~/.local/bin` is the sandbox's.
- Not applying the `ControlMaster` row was right (agent forwarding; nix change needing `re`): Darren's call.

1. `functions/_ui.sh:66`, low (also poly-research `scripts/sync.sh:19`, same finding in the server-infra plan).
   `ConnectTimeout` bounds the connect only: a link that drops after it (Wi-Fi switch, lid closed) stalls
   `backup` / `anki-backup` / `logbook-backup` after their work is done, until TCP gives up. Fix: add
   `-o ServerAliveInterval=5 -o ServerAliveCountMax=2` after `ConnectTimeout=5` (at most about 10 s more); the
   expected argument string in `test_status_put` follows.
2. Commits `758915a` (52 characters) and `bcb8171` (56), nit: subjects over the house limit of 50. Pushed, and
   history is not rewritten: no fix, keep to 50 next time.

Fix log (round 1, 2026-12-23): finding 1 applied in this commit (`_ui.sh`, `test_status_put`, two stubs now slice from `status-put`; poly-research
`f5bb98e`); finding 2 needs nothing.
