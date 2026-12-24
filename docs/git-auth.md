# Git and GitHub authentication

How git logs in to GitHub on these machines, and why. Config: `modules/apps/git.nix`. Decided 2026-12-21.

## The split: working repos HTTPS, hm's machinery SSH

- **Repos you work in** (everything under `~/Documents`, and `pull <repo>`) are HTTPS
  (`https://github.com/<owner>/<repo>.git`); git asks gh for the token.
- **hm's own machinery** stays SSH: the hm repo itself, its private flake inputs (`git+ssh://…`), and what
  activation clones (the Alfred workflows, `alfred.nix`). These run as root on the first `sure`, on the server, on
  a fresh Mac before gh exists, and over non-interactive SSH, where only the SSH key is available. hm installs gh,
  so hm itself never needs gh. `scripts/work-preflight.sh` checks the key before the first switch.
- **Elsewhere SSH too:** servers (no gh login: a deploy key, or the laptop's key lent with `ssh -A`) and the travel
  kit's `pull` (`travel.sh`, borrowed machines without gh).

Why HTTPS over SSH remotes:

- **Two accounts switch on their own.** git picks a credential helper by URL prefix, so `42pedago/*` and
  `42learners/*` get the work token and everything else gets the active account, with no `gh auth switch`. SSH
  cannot do this with one key (see below).
- **The secret is better kept.** The token sits in the macOS keychain, where other programs need approval to read
  it; the SSH private key is a plain file any process running as the user can read.
- **A leak costs less.** A token has scopes and is revoked on its own; an SSH key opens everything the account can
  reach until it is removed everywhere.
- **Sandboxed tools need no key.** GitBadge fetches through gh and never reads `~/.ssh`.
- **Any network.** HTTPS uses port 443; some networks block SSH's port 22.

The SSH key also signs every commit (`gpg.format = ssh`, the key in `flake.nix` `machines`) and logs in to other
machines, so every Mac has it anyway: one key, registered on GitHub as authentication **and** signing key.

## How it works

- **The remote URL decides.** `https://…` uses the credential helper; `git@github.com:…` uses the SSH key. The URL
  is per clone, in the repo's `.git/config`. Changing it (`git remote set-url origin <url>`) only edits that file
  and needs no login; the login happens at the next fetch or push.
- **Helpers** (`git.nix`): `https://github.com` → `gh auth git-credential` (the active account);
  `https://github.com/42pedago` and `/42learners` → `gh auth token --user pedago42tirana`, falling back to the
  active account where that account is not logged in. The empty `""` helper first clears the inherited one.
  Prefixes match whole path segments: `42pedagogy` does not match `42pedago`. Another org = one more line.
- **gh keeps one token per account** in the keychain and has no repo-to-account mapping, only an active account.
  `gh` commands (`gh pr`, `gh api`) follow the active account, which is always `darrenkuro`.
- **The work account never acts.** `pedago42tirana` is only ever the token git uses to fetch and clone
  `42pedago` / `42learners` repos (and the bocal clone tool, which asks gh for it by name). Never `gh auth switch`
  to it, never run a `gh` command as it (no `GH_TOKEN` for it), never create issues, PRs, comments or repos with
  it.
- **Pushes to the work orgs are blocked** (`git.nix` `url."readonly://…".pushInsteadOf`): any push URL under
  `42pedago/` or `42learners/` (HTTPS, `git@github.com:` or `ssh://`) is rewritten to `readonly://`, whose remote
  helper `git-remote-readonly` prints "push blocked" and exits before anything is sent. Fetch and clone are
  untouched. Gap: git does not rewrite an explicit `remote.<name>.pushurl`; `doctor audit` flags any that points at
  a work org (plain `doctor` reminds you to run it once the last audit is a month old). The complete fix is a read-only role for the work account in those orgs, on GitHub.

## New Mac

1. Command Line Tools, Nix, Homebrew (README).
2. SSH key: create it, add it on GitHub as authentication and signing key, load it into the agent (README).
3. Clone hm over SSH, run `scripts/work-preflight.sh`, then the first `sure`. Nothing in it needs gh.
4. `gh auth login -h github.com -p https -w` for **pedago42tirana first, darrenkuro last**, so darrenkuro ends
   up active with no switch.
5. `re`, then `doctor`.

## Logging in vs unlocking the keychain

- **`gh auth login -h github.com -p https -w`** gets a new token from GitHub through the browser. Needed once per
  account per machine, and again only if GitHub revokes the token.
- **Unlocking the keychain** (the Mac's login password) only opens the box the token is already in. The desktop
  session does it at login; an interactive SSH login does it through `scripts/ssh-keychain.sh`. The unlock lasts
  for that session only.
- **Non-interactive SSH** (`ssh host 'cmd'`) skips the login shell, so the keychain stays locked: gh then reports
  valid tokens as 401 and HTTPS git fails. Run such commands as
  `ssh -t host 'security unlock-keychain ~/Library/Keychains/login.keychain-db && cmd'`.
- **`re` warns** (activation `ghAuthCheck`) when `gh auth status` fails, naming both causes.

## When GitHub revokes credentials

From GitHub's docs on token expiration and on deleted SSH keys:

- A token or an SSH key unused for **one year** is revoked. GitBadge's fetches keep tokens in use.
- gh login tokens: at most **ten per user, app and scopes**. Past that GitHub revokes one, preferring a never-used
  one, then the least recently used. Logging in on many machines can push out a rarely used one.
- Any token pushed to a public repo or gist is revoked at once.

## One SSH key per account

Every SSH connection logs in as the same user, `git@github.com`; GitHub tells accounts apart only by the key, so
one key cannot be on two accounts ("Key is already in use"). SSH for a second account needs its own key and a host
alias in `~/.ssh/config` (`Host github-work`, `IdentityFile`, `IdentitiesOnly yes`), with that account's URLs
rewritten to `git@github-work:`. HTTPS avoids this: the token request carries the username.

## Checks

```sh
git config --show-origin --get-regexp '^credential\.'      # the helpers in effect
printf 'url=https://github.com/<owner>/x.git\n\n' | git credential fill | grep ^username=   # which account a URL gets
gh auth status                                              # both accounts ✓; over plain SSH unlock first
git push --dry-run https://github.com/42pedago/x.git HEAD   # must print "push blocked" (only ever test with a made-up repo name)
```
