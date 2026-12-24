# `doctor`: sections + parallel

Status: **done 2026-12-24** (steps 0–8 implemented; log at the end). Left for Darren: below.

Darren's decision (2026-12-24): `doctor` prints its checks under section headers and runs them at the
same time; `doctor <section>`, `doctor quick`, `doctor audit`; `doctor <host>` keeps working and takes
the same word. Exit status and summary stay as they are.

## Where the time goes

Darren's numbers, MacBook, sequential, ~13.7 s:

| Check             | Time  | What is slow                                     |
| ----------------- | ----- | ------------------------------------------------ |
| `_doctor_pushurl` | 5.8 s | `/usr/bin/find` over `~/Documents` + `~/.config` |
| `_doctor_hm`      | 2.2 s | `git fetch` (the `nix eval` is cached)           |
| `_doctor_key`     | 2.1 s | `ssh -T git@github.com`, then `gh api`           |
| `_doctor_hetzner` | 1.8 s | one ssh round trip                               |
| `_doctor_gh`      | 0.9 s | `gh auth status` (asks GitHub)                   |
| `_doctor_reboot`  | 0.7 s | `softwareupdate --list --no-scan`                |
| the other nine    | 0.1 s |                                                  |

Measured for this plan (2026-12-24, read-only):

- The pushurl walk is the whole 5.4 s: 100,000 directories, 5,574 `.git` (5,523 of them student clones
  under `42tirana/resources`); the `grep` costs nothing. `fd` gives the same 5,574 in 1.1–1.3 s.
  `-maxdepth 6` takes 0.7 s but misses 9 repos: not used.
- On a bad network one run took `git fetch` 46 s and `ssh -o ConnectTimeout=5 -T git@github.com` 30 s:
  `ConnectTimeout` bounds the connect only. `gh` has no time limit of its own. `softwareupdate` took
  20 s once. So the time limit has to wrap the command, whatever the tool.
- With every check running at once, the run lasts as long as its slowest check: hetzner, ~1.8 s. The
  first run after a change to the repo still pays the `nix eval` (4 s or more, as today).

## Sections

`doctor` prints the sections in this order; a section with no check on this machine is left out.
"quick" = what `doctor quick` does with the check.

| Section (word, title)                      | Check (`_doctor_<name>`)  | Runs on      | Slow part            | quick                    |
| ------------------------------------------ | ------------------------- | ------------ | -------------------- | ------------------------ |
| `hm`, "hm"                                 | `hm_repo`                 | all          | `git fetch`          | yes, without the fetch   |
|                                            | `hm_applied`              | all          | `nix eval` on a miss | yes, from the cache only |
| `accounts`, "accounts & keys"              | `claude`                  | Mac          |                      | yes                      |
|                                            | `gh`                      | not server   | `gh auth status`     | no                       |
|                                            | `key`                     | all          |                      | yes                      |
|                                            | `github_ssh`              | not server   | `ssh -T`             | no                       |
|                                            | `github_signing`          | not server   | `gh api`             | no                       |
|                                            | `wakatime`                | not server   |                      | yes                      |
|                                            | `apps`                    | Mac          |                      | yes                      |
| `server`, "server"                         | `hetzner`                 | Mac personal | ssh                  | no                       |
|                                            | `server`                  | server       |                      | yes                      |
| `machine`, "this machine"                  | `shortcuts`               | Mac          |                      | yes                      |
|                                            | `alfred`                  | Mac          |                      | yes                      |
|                                            | `touchid`                 | Mac          |                      | yes                      |
|                                            | `disk`                    | not server   |                      | yes                      |
|                                            | `jobs`                    | Mac          |                      | yes                      |
|                                            | `backups`                 | Mac personal |                      | yes                      |
|                                            | `reboot`                  | not server   | `softwareupdate`     | yes, uptime only on Mac  |
|                                            | `audit_age` (new, step 7) | Mac          |                      | yes                      |
| `audit`, "audit" (never in plain `doctor`) | `pushurl`                 | Mac          | the scan             | no                       |

Changes to the checks themselves:

- `_doctor_hm` goes; `hm_repo` and `hm_applied` become two checks, so the fetch and the eval overlap.
  Both get default arguments (`${1:-$HM}`, the two generation links, the system link), so the plan
  calls them bare and the tests keep passing paths.
- `_doctor_key` splits in three: `key` (the file is there), `github_ssh` (GitHub SSH auth),
  `github_signing` (signing key registered). Same lines, same wording, same `_doctor_locked` branch.
  `key` is the only one a server runs, as today. The `pbcopy < key` / `cat key` text moves to a
  small `_doctor_key_show`.
- `pushurl` moves to `audit` and scans with `fd` (step 6).
- Per machine, compared with today: Mac personal and Mac work run the same checks minus `pushurl`;
  ft (`hm gh key disk wakatime reboot`) and hetzner (`hm key server`) run exactly what they run now.

## Command line

```
doctor                                  every section (not audit)
doctor <section>                        one of: hm accounts server machine
doctor quick                            local checks only: no network, under a second
doctor audit                            slow scans that rarely change
doctor <ssh-host> [<section>|quick|audit]   that machine's own doctor over ssh
```

Parsing (one helper, `_doctor_is_mode <word>`: true for `hm accounts server machine quick audit`):

| Arguments                                                     | Result                                                                         |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| none                                                          | local, every section                                                           |
| `hm`, `quick`, …                                              | local, that mode                                                               |
| `work`                                                        | remote `work`, every section (any word that is not a mode is a host, as today) |
| `work quick`                                                  | remote `work`, mode `quick`                                                    |
| `work bogus`, `quick hm`, `a b c`, any word starting with `-` | the usage line on stderr, return 2                                             |

- Usage line: `usage: doctor [<ssh-host>] [hm|accounts|server|machine|quick|audit]`.
- Remote: the same two ssh calls as today; the command becomes `… && doctor${mode:+ $mode}'` (the mode is
  one of six fixed words, checked here first, so nothing foreign reaches the remote shell; with no mode
  the string is byte-for-byte today's, which `test_doctor_remote` checks).
- A remote still on the old `doctor` reads `quick` as a host and answers `doctor: quick unreachable`,
  status 1. That is the sign it needs `hmpll`; no code for it.
- A mode with no check on this machine (`doctor server` on the iMac, `doctor audit` on Linux): the
  title, then `▲ no <mode> checks on this machine`, return 0.
- Exit status: 0 all passed, 1 one or more ✗, 2 usage, 130 interrupted; a remote run passes its own on
  (127 = no doctor there), as today.

## Output

Title as today, with the mode added when there is one; each section under a lighter rule; one blank
line and the summary at the end. Check lines keep their exact wording.

```
━━━ hm doctor (PERSONAL)

── hm
  ● hm repo (clean, pushed, up to date)
  ● hm applied (generation matches the repo)

── accounts & keys
  ● Claude Code installed + logged in
  ● gh: darrenkuro active, pedago42tirana logged in (git fetch only)
  ● ssh key present (~/.ssh/id_rsa.pub)
  ● GitHub SSH auth
  ● GitHub signing key registered
  ● WakaTime API key
  ● Slack signed in (2 workspace(s))

── server
  ○ hetzner…                      ← only on a terminal, while that check is still running
  
── this machine
  ● window tiling shortcuts (Fill + Halves)
  ▲ up 20 days, restart when convenient

  ● all checks passed
```

- `_doctor_section <word>` (in `doctor.sh`, only doctor uses it):
  `printf '\n%b──%b %b%s%b\n' "$_C_CYAN" "$_C_RESET" "$_C_BOLD" "<title>" "$_C_RESET"`.
- Title: `_header "hm doctor ($HM_PROFILE${mode:+, $mode})"`, for example `hm doctor (PERSONAL, quick)`.
- The pending line (`_task "<check name, _ as space>…"`) is printed only when stdout is a terminal and
  the next check to print has not finished; it is erased with `\r\033[K` before that check's lines.
  Piped, captured or over `doctor <host>` (no tty there): no pending line at all.
- Because every check is buffered, `hm applied` loses its own `_task "hm applied (evaluating…)"`, and
  `_doctor_cant` (which only cleared that line) is replaced by `_warn` and deleted.
- New lines, all ▲ and not counted: `<check>: can't tell (no answer in <n>s)` on a time limit;
  `hm applied: can't tell (not evaluated since the last change; run: doctor hm)` in quick mode on a
  cache miss; `<check>: can't tell (the check did not finish)` if a check's process died.

## How the checks run at once

Mechanism: **zsh background jobs, one per check, each writing to its own files in a private
`mktemp -d` directory that a trap removes; the runner waits for them in plan order and prints each
file whole.** All of it inside one subshell.

Why not coprocs: zsh has one coproc slot (a second `coproc` replaces the first), so 15 checks would
need hand-moved file descriptors; a pipe gives no "has it finished?" without a non-blocking read (the
pending line needs it); the issue count would need a second channel; and a descendant holding the
pipe open delays the end-of-file. Files give all four for free and are easy to read back in a test.
Why a subshell: job control is off inside it (no `[1] 12345` notices in an interactive shell), its
traps and variables never reach the caller's shell, and in an interactive shell it is one foreground
process group, so Ctrl-C reaches every check and every command under it.

One plan function replaces the `if` ladder in `doctor`:

```sh
# _doctor_plan: "<section> <check> <q|->" per line, in print order, for this machine (q = also in quick)
_doctor_plan() {
    echo "hm hm_repo q"
    echo "hm hm_applied q"
    [ "$HM_TAG" = MAC ] && echo "accounts claude q"
    [ "$HM_PROFILE" = SERVER ] || echo "accounts gh -"
    …
    return 0
}
```

The mode picks lines from it: none → every section but `audit`; `quick` → the `q` lines but `audit`,
with `_doctor_quick=1`; anything else → that section (`awk -v m="$mode"`, one line).

Runner. This exact shape was run with stub checks on this Mac (zsh 5.9.2): `zsh -n`, shellcheck as bash,
`warn_create_global`, a pipe closed early and Ctrl-C through a pty all came out clean. Keep it:

```sh
# _doctor_local <mode>: the title, then every picked check at once, printed in plan order
_doctor_local() {
    local _mode=$1 _plan _doctor_quick="" _doctor_dir="" _doctor_pids=()
    [ "$_mode" = quick ] && _doctor_quick=1
    _plan=$(…)                                   # _doctor_plan, filtered by the mode
    _header "hm doctor ($HM_PROFILE${_mode:+, $_mode})"
    if [ -z "$_plan" ]; then _warn "no $_mode checks on this machine"; return 0; fi
    _doctor_dir=$(mktemp -d "${TMPDIR:-/tmp}/hm-doctor.XXXXXX") || return 1
    (
        trap _doctor_cleanup EXIT                # /bin/rm -rf, only when the path matches */hm-doctor.*
        trap 'kill "${_doctor_pids[@]}" 2> /dev/null; exit 130' INT TERM HUP
        trap 'exec > /dev/null 2>&1; kill "${_doctor_pids[@]}" 2> /dev/null; exit 141' PIPE
        _doctor_run "$_plan"
    )
}

# _doctor_run <plan>: start every check, then print them in order; returns 1 when any counted a problem
_doctor_run() {
    local _sec _chk _q _n=0 _last="" _pend _c _total=0
    while read -r _sec _chk _q; do
        _n=$((_n + 1))
        (
            trap - INT                           # see "zsh facts" 1
            _issues=0
            "_doctor_$_chk"
            echo "$_issues" > "$_doctor_dir/$_n.n"
        ) > "$_doctor_dir/$_n.out" 2>&1 < /dev/null &
        _doctor_pids+=($!)
    done <<< "$1"
    _n=0
    while read -r _sec _chk _q; do
        _n=$((_n + 1))
        [ "$_sec" = "$_last" ] || _doctor_section "$_sec"
        _last=$_sec _pend=""
        if [ -t 1 ] && [ ! -e "$_doctor_dir/$_n.n" ]; then _task "${_chk//_/ }…" && _pend=1; fi
        wait "${_doctor_pids[$_n]}" 2> /dev/null
        [ -n "$_pend" ] && printf '\r\033[K'
        cat "$_doctor_dir/$_n.out"
        if _c=$(cat "$_doctor_dir/$_n.n" 2> /dev/null); then
            _total=$((_total + _c))
        else
            _warn "${_chk//_/ }: can't tell (the check did not finish)"
        fi
    done <<< "$1"
    printf '\n'
    …                                            # today's summary on _total; return 1 when it is > 0
}
```

- `<n>.out` is the check's stdout and stderr; `<n>.n` is its issue count, written last, so it is also
  the "finished" marker. A check runs in its own subshell, so `_issues` cannot come back any other way
  (lesson 2026-12-23).
- Order is the plan's, whatever finishes first; a block is printed whole, so nothing interleaves.
- `< /dev/null` on every check is required: `ssh` reads stdin and would eat the plan the loop reads.

Time limit, one helper, the only way a check may reach the network or a slow daemon:

```sh
# _doctor_within <seconds> <command…>: run it with stdin passed on; past <seconds> it is killed and
# the status is 124. Any other status above 125 comes back as 1 (lesson 2026-12-23: a function ending
# a pipeline must not return 128+).
_doctor_within() {
    local _secs=$1 _pid _timer _sleep _rc
    shift
    (trap - INT; "$@") <&0 &
    _pid=$!
    (
        sleep "$_secs" &
        _sleep=$!
        trap 'kill $_sleep 2> /dev/null; exit 0' TERM INT
        wait $_sleep && kill "$_pid" 2> /dev/null
    ) > /dev/null 2>&1 < /dev/null &
    _timer=$!
    wait "$_pid"
    _rc=$?
    kill "$_timer" 2> /dev/null
    wait "$_timer" 2> /dev/null
    [ "$_rc" -eq 143 ] && return 124
    [ "$_rc" -gt 125 ] && return 1
    return "$_rc"
}
```

Call sites and what a 124 means there:

| Check            | Call                                                                                                                                                       | On 124                                              |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| `hm_repo`        | `GIT_SSH_COMMAND=… GIT_TERMINAL_PROMPT=0 _doctor_within 10 git -C … fetch -q` (zsh exports the two assignments to the commands inside the function; tried) | as a failed fetch today: "as of the last fetch"     |
| `gh`             | `_gh=$(_doctor_within 8 gh auth status …)`                                                                                                                 | ▲ `gh login: can't tell (no answer in 8s)`          |
| `github_ssh`     | `_out=$(_doctor_within 8 ssh … -T git@github.com 2>&1)`, then `grep` on `$_out`                                                                            | ▲ `GitHub SSH auth: can't tell (…)`                 |
| `github_signing` | `_keys=$(_doctor_within 8 gh api …)`, then `grep -qF` on `$_keys`                                                                                          | ▲ `GitHub signing key registration: can't tell (…)` |
| `hetzner`        | `_hz=$(_doctor_server_probe \| _doctor_within 15 ssh … hetzner sh -s 2> /dev/null)` (the probe's own limits add up to 20 s)                                | ▲ `hetzner: can't tell (no answer in 15s)`          |
| `reboot` (Mac)   | `_doctor_within 5 softwareupdate --list --no-scan`                                                                                                         | nothing (it is a hint)                              |

Every other verdict stays: a refused or failed connection is still the ✗ it is today. The ssh options
(`BatchMode`, `ConnectTimeout=5`) stay. `nix eval` and the audit scan get no limit (local, and they
end). Quick mode never calls `_doctor_within`: the `-` checks are not picked, `hm_repo` skips the
fetch, `reboot` skips `softwareupdate`, and `_doctor_hm_eval` returns the "not evaluated" text
instead of running `nix` when the cache misses.

Ctrl-C and leftovers:

- On a terminal the subshell and everything under it are one foreground process group: Ctrl-C reaches
  every check and every command; the runner's trap removes the directory and exits 130. Tried through
  a pty: status 130, no job notice, no trap or variable left in the calling shell, no process left
  (plain commands, commands inside `$( )`, commands under `_doctor_within`, functions), directory gone.
- With no terminal (`doctor <host>` when the local ssh is cut, or a `kill`): the trap kills the check
  subshells and removes the directory; a command already running ends on its own time limit (15 s at
  most; a `nix eval` runs to its end). Accepted.
- `head`-style early close of a pipe: the PIPE trap cleans up without the loop described below.

zsh facts the prototype hit (each cost a failed run; write them to `.claude/lessons.md` in step 8):

1. A background job started where job control is off (any subshell) ignores SIGINT, and so does every
   command it starts: Ctrl-C left `sleep`, `ssh` and `nix` running. `trap - INT` first thing in the
   job puts the default back; a command started with `&` inside that job needs it again
   (`(trap - INT; "$@") &`).
2. `trap … EXIT` set inside a function runs when that function returns, after its locals are gone
   (the directory name was empty, nothing was removed). Set it in the subshell body, not in
   `_doctor_run`.
3. `trap 'exit 130' PIPE` loops forever on "write error: broken pipe" (the exit flushes stdout, which
   raises PIPE again). Point stdout at `/dev/null` in the trap before `exit`.
4. A test stub that stands in for a hanging command must `exec sleep <n>`: a plain `sleep` inside a
   function is a child the time limit does not kill.

## Files to change

- `functions/doctor.sh`: everything above.
- `tests/functions.zsh`: the doctor tests (below).
- `README.md` (lines ~181–190), `CLAUDE.md` ("Shell Functions", the `doctor` paragraph),
  `docs/manual-setup.md` (intro), `docs/git-auth.md` (the pushurl gap: `doctor audit` flags it).
- `.claude/todo.md`, `.claude/lessons.md`, this file's Status and log.
- No nix file, no new package: `fd` is already in `home.nix` for every machine; `doctor`'s
  `REQUIRED_TOOLS` stays `(jq)`.

## Steps (one implementer, one commit each)

Before every commit: `dprint fmt <the files you changed>` and `scripts/check.sh` (`--fast` while
iterating); stage by name; push to `origin main` after each. Never run `re`, `sure` or any switch:
function edits load in a new shell. Run the real thing with
`HM=$HOME/.config/home-manager HM_TAG=MAC HM_PROFILE=PERSONAL HM_NAME=MAC zsh -f -c 'source "$HM/scripts/source.sh"; doctor'`.
`doctor` is read-only apart from its cache, the fetch in `$HM` and (step 7) one stamp file.

0. **Baseline.** `scripts/check.sh --fast` is green. Save `doctor`'s output and `time` to the
   scratchpad (`before.txt`); the check lines of the final run must match it, `pushurl` aside.
1. **Split, no behavior change.** `key` → `key` / `github_ssh` / `github_signing` + `_doctor_key_show`;
   default arguments for `hm_repo` and `hm_applied`, `_doctor_hm` deleted; `_task` and `_doctor_cant`
   out of `hm_applied`. `doctor` calls the new names in today's order. Tests: `test_doctor_parts`'
   list, `test_doctor_locked` calls `_doctor_claude; _doctor_gh; _doctor_github_ssh; _doctor_github_signing`.
   Commit: `refactor(doctor): split the key and hm checks`.
2. **Time limits.** `_doctor_within` and the six call sites, with the 124 branches. Tests:
   `test_doctor_within` (below); in `test_doctor_locked`'s shape, `_doctor_within() { return 124; }` →
   the three ▲ lines and `_issues` 0. Commit: `feat(doctor): time-limit the network commands`.
3. **Plan + section headers, still one after the other.** `_doctor_plan`, `_doctor_section`; `doctor`
   loops over the plan and calls each check with `< /dev/null` (see above), printing a header when the
   section changes. `pushurl` is still run here (listed under `audit` in the plan, picked for now).
   `test_doctor_parts` becomes `test_doctor_plan`. Commit: `feat(doctor): group the checks in sections`.
4. **Modes.** `_doctor_is_mode`, the parsing table, the mode filter, the title, `_doctor_quick` in
   `hm_repo`, `_doctor_hm_eval` and `reboot`, the "no checks" line, the mode passed to the remote;
   `audit` leaves plain `doctor`; the header comment (below). Tests: `test_doctor_args`,
   `test_doctor_quick`, more cases in `test_doctor_remote`. Commit:
   `feat(doctor): add section, quick and audit runs`.
5. **Parallel.** `_doctor_local`'s subshell, `_doctor_run`, `_doctor_cleanup`, the traps; the
   sequential loop goes. Tests: `test_doctor_run`. Then by hand: `time` of `doctor` (aim ≈ 2 s with a
   warm eval cache) and of `doctor quick` (< 1 s); `diff` against `before.txt`; the pty check (drive
   `zsh -f -i` from a short python `pty.fork` script in the scratchpad: source, run `doctor`, send
   `\x03` after 0.5 s, then `echo $?; trap; jobs`, then `ps` for leftovers and `ls $TMPDIR/hm-doctor.*`);
   `doctor | head -3` returns at once and leaves no directory;
   `zsh -f -c 'setopt warn_create_global; source …; doctor quick' 2>&1 | grep 'created globally'` is
   empty. Commit: `feat(doctor): run the checks in parallel`.
6. **Cheaper audit.** `pushurl` lists the repos with
   `fd -HI -t d --prune -E node_modules '^\.git$' "$HOME/Documents" "$HOME/.config" -X grep -lE '<the same pattern>' '{}/config'`
   (prints `…/.git/config`, so the `${_f%/.git/config}` strip stays; `{}config` without the slash is
   wrong, tried); no `fd` on PATH → ▲ `push URLs: can't tell (fd not on PATH)`. Check the count
   against the old `find` once by hand (5,574 on 2026-12-24). Test: `test_doctor_pushurl` (skip, exit
   77, without `fd`): a sandbox repo whose config has `pushurl = git@github.com:42pedago/x.git` → ✗
   naming the repo, `_issues` 1; without the line → ●. Commit: `perf(doctor): scan for push URLs with fd`.
7. **Audit reminder.** `doctor audit` touches `${XDG_STATE_HOME:-$HOME/.local/state}/hm/doctor-audit`
   when it ends; `_doctor_audit_age` (Mac, section `machine`, quick) prints
   ▲ `audit: last run <n>d ago` (or `never run`) + `→ run: doctor audit` when the stamp is missing or
   older than 30 days, else nothing. Reason: out of the daily run, the one check guarding the work-org
   push block would never run again. Test with `_doctor_mtime` stubbed. Commit:
   `feat(doctor): remind when the audit is a month old`. Own commit so Darren can drop it.
8. **Docs.** The files listed above; in `.claude/todo.md`: tick this plan's item, extend "New `doctor`
   on the other machines" (below), reword the push-block item to "flagged by `doctor audit`"; the four
   zsh facts into `.claude/lessons.md`; this file: Status → done + a log of commits and timings.
   Commit: `docs(doctor): describe sections, quick and audit`.

Header comment for `doctor` (the `--help` text; `test_help` needs the name in it):

```sh
# doctor [<ssh-host>] [<section> | quick | audit] — verify per-machine state that hm can't fully manage.
#
#   doctor              every section: hm, accounts, server, machine
#   doctor <section>    one of them (doctor hm)
#   doctor quick        local checks only: no network, under a second
#   doctor audit        slow scans that rarely change (a push URL to a work org); never part of plain doctor
#   doctor <ssh-host>   that machine's own doctor over ssh (doctor work, doctor work quick; hm pulled there);
#                       keychain-backed checks say "can't tell" there, as the login keychain stays locked over ssh
#
# The checks run at once, each network command under a time limit, and print in a fixed order.
# Companion checklist: docs/manual-setup.md (add new items there first,
# then a check here, then automate where possible).
#
# ● ok   ✗ a problem, counted (doctor returns 1)   ▲ can't tell, or a hint; not counted
#
# One function per check below (_doctor_plan lists them by section); each adds to _issues (dynamic scope).
```

## Tests (`tests/functions.zsh`)

No test may reach a host, and none may wait for a real time limit. The existing doctor tests stay,
with the edits named in steps 1–3.

- `test_doctor_plan` (was `test_doctor_parts`): `_doctor_plan` under the four (tag, profile) pairs
  equals the table above, line for line. No stub needed: it only prints.
- `test_doctor_args` (section parsing): with `_doctor_local() { print "local:$1"; }` and
  `_doctor_remote() { print "remote:$1:${2-}"; }`, every row of the parsing table: the printed word,
  or status 2 with the usage line on stderr.
- `test_doctor_remote`: add `doctor work quick` → the remote command ends `&& doctor quick'`.
- `test_doctor_run` (order, no interleaving, really parallel): a stubbed `_doctor_plan` with two
  sections and four stub checks. `a` (first) waits up to 5 s for a file that `d` (last) creates, then
  prints two lines: it can only pass when the checks overlap, and its lines must still come first. `b`
  prints a line, sleeps 0.2 s, then `_doctor_bad`; `c` prints nothing; `d` writes to stderr too. The
  whole plain output equals one expected string (title, both headers, the lines in plan order, the
  blank line, `✗ 1 issue(s) need attention`), status 1, and with `TMPDIR=$SANDBOX/tmp` no
  `hm-doctor.*` is left. A second run with only passing stubs: `● all checks passed`, status 0.
- `test_doctor_quick` (no network): (a) every `_doctor_<check>` stubbed to append its name to a file:
  `doctor quick` as Mac personal runs exactly the `q` rows (compare sorted: they run at once), and no
  `gh`, `github_ssh`, `github_signing`, `hetzner`, `pushurl`; (b) the real `hm_repo` (on an `hm_repo`
  sandbox repo), `hm_applied` and `reboot` under `_doctor_quick=1`, with `ssh`, `gh`, `nix`,
  `softwareupdate` and `_doctor_within` stubbed to append to `$SANDBOX/net.log` and `git` wrapped
  (`git() { [[ " $* " == *" fetch "* ]] && print fetch >> $SANDBOX/net.log; command git "$@"; }`): the
  log stays empty, `hm repo` says "as of the last fetch", `hm applied` says "not evaluated since the
  last change".
- `test_doctor_within`: status passed on (`false` → 1, `true` → 0); stdin passed on
  (`print x | _doctor_within 5 cat`); a function as the command; `_doctor_within 1 sleep 5` → 124 in
  under 4 s by `$SECONDS`; a stub returning 255 → 1.
- `test_doctor_pushurl`, the audit stamp test: steps 6 and 7.

Gate: `scripts/check.sh` all green before each commit (syntax, shellcheck with `shell=bash`, the tests,
the nix evals). The skeletons above pass `zsh -n`; `${_chk//_/ }` and `+=()` are fine for shellcheck's
bash parser; do not use zsh-only expansions (`${(f)…}`) in `doctor.sh`. shellcheck's SC2030/SC2031
(a variable set in a subshell and read outside) fail the gate: that is why `mktemp` runs before the
subshell and the runner sums into `_total`, not `_issues`.

## Left for Darren (goes into the todo item in step 8)

- `hmpll` on the iMac, hetzner and ft before `doctor work quick` works (an old doctor there answers
  "quick unreachable").
- One real Ctrl-C during `doctor` on the MacBook, and one run of `doctor` plus
  `zsh -f $HM/tests/functions.zsh` on ft and hetzner: the SIGINT and trap behavior was tried on macOS
  zsh 5.9.2 only.

## Defaults taken in this plan (reversible, say so to change)

- Four sections, named `hm`, `accounts`, `server` (singular: it also names hetzner's own health),
  `machine`; app sign-ins (Slack, Dropbox, Brave Sync) sit under accounts, Alfred and Touch ID under
  machine.
- A time limit is ▲ "can't tell", not ✗: no answer says nothing about the login.
- `doctor quick` on a cache miss prints ▲ for `hm applied` instead of evaluating (keeps it under 1 s).
- `fd` for the audit scan (no fallback to `find`: one code path), and the 30-day audit reminder.

## Log (2026-12-24)

| Step | Commit    | What                                                                        |
| ---- | --------- | --------------------------------------------------------------------------- |
| 1    | `7414c12` | split the key and hm checks                                                 |
| 2    | `1f42469` | `_doctor_within` + the six call sites                                       |
| 3    | `e120e17` | `_doctor_plan`, section headers                                             |
| 4    | `fdd76ff` | modes (`a3ea0d1` fixed a shellcheck failure pushed with it: lesson written) |
| 5    | `bbd89a8` | parallel runner                                                             |
| 6    | `79117b4` | `fd` for the audit scan (5,574 `.git`, same list as `find`)                 |
| 7    | `ab3a3b9` | 30-day audit reminder                                                       |
| 8    | this one  | docs                                                                        |

Timings, MacBook, warm eval cache: `doctor` 14.1–14.9 s before, 2.24–2.45 s after (five runs; one earlier run
on a slow network was 10 s, bounded by the 8–10 s limits); `doctor quick` 0.17–0.21 s; `doctor audit` 12.4 s →
1.9 s. Five runs printed byte-identical output but for the disk figure; against the old doctor the check lines are
the same (pushurl moved to `audit`; `hm applied (evaluating…)` gone). Ctrl-C through a pty at 0.2, 0.5 and 1.2 s:
status 130, no trap, job, process or `hm-doctor.*` left. `doctor | head -3`: status 141, nothing left, but it ends
after the first check (~2.4 s), not at once: the runner only meets the closed pipe at its next write.
`warn_create_global`: clean. Not run: `doctor work` (the iMac has the old doctor until `hmpll`).

Deviations: the time-limit test is `test_doctor_timeout` and also covers hetzner; `test_doctor_sections` and a
"check died" case in `test_doctor_run` were added; an empty host word (`doctor ""`, `doctor "" quick`) is a usage
error; on a Mac, `hm applied` in quick mode also reads ▲ when only the darwin attr misses the cache (else a run
after `sure` would read ✗).
