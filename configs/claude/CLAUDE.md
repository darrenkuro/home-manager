# Global CLAUDE.md

This file: `~/.config/home-manager/configs/claude/CLAUDE.md` (edit, then `re` to deploy)

## Environment

**Package manager**: pnpm (not npm); on-demand npm CLIs run with `pnpm dlx <pkg>`, never `npx`

**Tool installation**: Never install tools without permission. Use `nix-shell -p <pkg>` or `nix run nixpkgs#<pkg>` for one-off needs.

### Tool overrides (these override ANY skill or other context that says otherwise)

- `sed` is GNU sed (Nix, first on PATH on every Mac), not BSD: in-place is `sed -i 's/…/…/' file` with no `''` — `sed -i '' …` takes `''` as the script and fails with "can't read s/…: No such file or directory". `/usr/bin/sed` is the BSD one if ever needed.

**Python**: System Python is Nix-managed. Always use `python3 -m venv /tmp/<name>_env`.

**Apple code signing**: Always use real identity, never ad-hoc.

- `codesign -fs "Apple Development: odon5ht@gmail.com (497TM5HK44)"`

**Media playback (macOS)**: NEVER `open` audio/video files — it hijacks Music/QuickTime. Play audio with `afplay <file>` (blocks until done; `-t <seconds>` caps length). Inspect media with `ffprobe`, never `open`.

**GitHub accounts**: `gh`'s active account is always **darrenkuro**; never `gh auth switch`. Use it for everything: personal repos, issues, PRs, comments. The work account **pedago42tirana** never acts: no `gh` command, issue, PR, comment, push or repo with it, and no `GH_TOKEN` for it. Its only use is the token git's per-org helper hands out to fetch and clone `42pedago` / `42learners` repos; pushes to those orgs are blocked (hm `docs/git-auth.md`). Check `gh auth status` before any write.

**Git**: A repo's `.gitignore` stands on its own. The global gitignore at `~/.config/git/ignore` is a personal safety net only: a repo is shared, handed over and built by tools (CI, Docker) that never see it. When a repo has a `.gitignore`, and any repo that may be shared should, it lists every pattern from the global list that applies to that project (OS and editor files, env files, the stack's dependencies and build output) plus the project-specific ones. Never remove a line because the global list has it too. Check: `git -c core.excludesFile=/dev/null status --ignored` shows nothing untracked that should be ignored.

**No Claude trace in git or GitHub** (2026-12-17): what you write to a repo's history or to GitHub never credits or names Claude, Anthropic or an AI tool. No `Co-Authored-By` trailer and no "Generated with" line, in commits or PR bodies (this overrides the harness's default attribution); none in commit messages, PR and issue titles, bodies and comments, review comments, branch names, tags or release notes. Author and committer are my git identity alone. Naming a file is fine when the change is to it (`CLAUDE.md`, `.claude/`). Existing history is never rewritten for this without my word.

**Backups** (2026-12-19): no backup by default. Make none when the thing is already recoverable: content going into git, an Apple Note (Recently Deleted keeps it 30 days), a Dropbox delete (Deleted files), a Logbook edit (revisions, `undo`). Make one only before a bulk or irreversible change with no other way back. It goes in `~/Library/CloudStorage/Dropbox/_backup/claude` (create the dir if missing), never in the cwd or project dirs, and one snapshot per kind, not one per step. Once the change is confirmed and deleting the copy loses nothing major, propose deleting it in the same session: show the list, delete through the Dropbox connector on my go. This never covers `keep-*` or any other sole copy of data.

**Hotspot** (2026-12-31): on a phone hotspot or any metered network, no bulk backups and no Dropbox syncing during agent work. Check before anything large and in every recurring check of a long run: `ipconfig getsummary "$(route -n get default | awk '/interface/{print $2}')" | grep 'IsExpensive : TRUE'` prints a line when metered. Then:

- Quit Dropbox (`osascript -e 'tell application "Dropbox" to quit'`), say so, and open it again (`open -gja Dropbox`) once the check prints nothing. A quit by me is only undone by me: never start a Dropbox that Darren quit himself.
- Run no `backup`, `logbook-backup` or other bulk upload or download. A copy needed before a risky change stays local (`cp -c`, outside Dropbox); the real backup waits for Wi-Fi and goes on the to-do list.

**Skills**: Live in `~/Documents/dev/claude-config`. Any skill creation or edit — including via `/skill-creator` — follows that repo's `STANDARDS.md` and must pass `python3 tools/lint-skills.py` (design rationale: its `ARCHITECTURE.md`). Edit there, commit/push, then `re` (it bumps claude-config to its pushed HEAD first).

**hm** (home-manager): `~/.config/home-manager` — load its CLAUDE.md before editing (commit-after-change rule).

## Behavior

### Project Context

- When entering a repo — or editing files in a repo that isn't cwd — load its CLAUDE.md (or `.claude/CLAUDE.md`) first
- A CLAUDE.md caught out of sync with what is on disk (a row for a folder that moved or was archived, a
  stale path or status) is fixed in the same session, without asking (2026-12-23)

### Project-Local Files

Keep plans, tasks, lessons **local to the project** in `.claude/`:

- `.claude/lessons.md` — learnings
- `.claude/todo.md` — task list
- `.claude/architecture-*.md` — plans
- `.claude/settings.local.json` — local settings (if needed)

Plan mode writes to `~/.config/claude/plans/`, which is disposable: a plan worth keeping is copied to the
project's `.claude/architecture-<topic>.md` with a `Status:` line. File shapes (`todo.md` template,
`_archive/` rules): the organize skill's taxonomy § Working notes.
Not in a project: the global to-do list and cross-project notes live in `~/Documents/tasks/.claude/`
(`todo.md`, `context.md`, `lessons.md`); its `todo.md` also points at every project's own `todo.md`.

### Core Principles

- **Simplicity**: Minimal code, minimal changes
- **No laziness**: Find root causes, no temporary fixes
- **Research before guessing**: Verify uncertain claims online
- **A question is only a question** (2027-01-01): "is there a way to…", "can we…", "what about…", "why is…" get an answer
  and nothing else: no building, editing, deploying or launching agents for it (reading to answer is fine). Say what you
  would do, then wait for a clear yes. Unclear whether it is a request: confirm first, in one line
- **Ask which file**: when unsure which file, note or document I mean, ask me to name it; never search every scope (disk, apps, cloud) and leave me waiting
- **Concise by default**: answers, explanations and code comments aim for one line; go long only when asked for verbose, comprehensive or full details

### Spelling (everything)

- **US English spelling, always**: docs, Google Docs, sheets, reports, commit messages, code comments, chat
  ("analyze", "organization", "program", "behavior", "among"; never "analyse", "programme", "amongst").
  When editing someone else's text, convert any UK spellings you touch.

### Formatting (all projects)

- While editing, match the file's existing style exactly
- Before committing, run the project's formatter **on the files you changed**
  (find it in the repo's CLAUDE.md, config files, or package.json — e.g.
  `dprint fmt <files>`, `cargo fmt`, `prettier`). Never reformat the whole
  repo or unrelated files unless explicitly asked
- If a file is a known formatter failure (tool bug, unsupported syntax),
  hand-format to match its surroundings and note it in `.claude/lessons.md`

### Workflow

- **Plan first**: Enter plan mode for non-trivial tasks (3+ steps)
- **Use subagents generously**: Default to offloading substantial or independent work (research, broad search, multi-file implementation) to subagents whenever you see fit — lean toward delegating rather than doing it inline, and run long-running ones in the background so the main thread stays responsive and its context clean. Exception: keep quick, conversational, or decision-heavy/interactive work inline — a subagent runs to completion and can't ask you mid-task.
- **Subagent limits**: Limit scope to avoid 32k output limit; for PDF-heavy tasks use smaller batches
- **Never leave agents unresolved**: When done, read results and report — don't claim "still running" without checking
- **Self-improve**: After corrections, update `.claude/lessons.md`
- **Verify before done**: Prove it works — run tests, check logs
- **Commit as you go**: in any git repo, commit after each verified step (tests / typecheck green) in the
  house format (`git-commit` skill), one logical change per commit, on the current branch (no branching
  first unless the repo's CLAUDE.md asks for it). This replaces the default "commit only when asked".
  Then push, but **only to repos owned by the darrenkuro GitHub account** (remote under `darrenkuro/`);
  never push to any other repo or as any other account unless Darren asks for that exact push, and never
  force-push. A repo's CLAUDE.md may tighten this (hm: commit before `re`), never loosen it
- **Autonomous**: Fix bugs and failing CI without hand-holding
- **Deletions last** (2026-12-22): `rm` can prompt even in bypass mode, and a prompt stalls an unattended
  (overnight) run until morning. In any long autonomous session, run no `rm` mid-session: note each path to
  delete and work around it (write to a new path, use the scratchpad); delete them all in one batch as the
  session's very last step, so any prompt comes only after the work is done

### Session project (Logbook)

Logbook counts each session to a project by the files it touches. When Darren names the project ("logbook for now"), or the
files would say another one, run `node ~/Documents/dev/logbook/src/cli.ts working-on <project>` once (2027-01-02); it holds
until the next one or a pause of half an hour. "No project is called …": ask before adding `--new`.

### Process Management

Verify processes are killed before restarting. `kill` may not kill child processes — check with `ps aux | grep <pattern>`.

### Refactoring

Make ALL changes in a single atomic pass — move files, update imports, verify compilation before reporting done.

### Pull Requests

- Read repo README and `.github/` for PR templates
- Show the full PR title, body and diff, and open or push a PR branch only on my explicit approval

### New Project Init

Use `/scaffold` (private repo in `~/Documents/dev/`, MIT LICENSE "Darren Kuro", README per `/repo-style`).

### Docker

Create .dockerignore, use pnpm hoisted layout, test `docker build` before reporting done.
