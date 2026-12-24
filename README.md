<h1 align="center">Home Manager</h1>

<p align="center">
    <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square&logo=opensourceinitiative&logoColor=white" alt="License"/>
    <img src="https://img.shields.io/badge/status-maintained-brightgreen?style=flat-square&logo=git&logoColor=white" alt="Status">
</p>

> Declarative user environment for macOS and rootless Linux, powered by Nix flakes.

---

## Overview

Personal [Home Manager](https://github.com/nix-community/home-manager) configuration that defines shell, editor, toolchain, and dotfile setup across four machines. The Linux target (42 school) runs without root privileges, so the config is designed to work in a rootless Nix installation.

## Targets

| Target     | System           | Description                     |
| ---------- | ---------------- | ------------------------------- |
| `mac`      | `aarch64-darwin` | Personal macOS (Apple Silicon)  |
| `mac-work` | `aarch64-darwin` | Lean work macOS (Apple Silicon) |
| `ft`       | `x86_64-linux`   | 42 school Linux (rootless)      |
| `hetzner`  | `x86_64-linux`   | Personal server (Ubuntu)        |

Three parameters flow through the entire config, conditionally including modules, packages, and aliases per target: `tag` (`mac`/`linux`, OS), `profile` (`personal`/`work`/`server`, purpose), and `machine` (machine key, for one-machine quirks). The `server` profile is a minimal headless allowlist: shell backbone (zsh, starship, git, direnv, ssh) plus eza/fd/fzf/bat/jq and neovim — no dev toolchains or GUI-adjacent modules.

### Travel kit

For machines that aren't mine (no Nix, no root), `travel.sh` is a self-contained
portable subset — curated aliases, the dependency-free functions, my starship
config and global gitignore, with missing tools fetched as static builds:

```bash
source <(curl -fsSL tinyurl.com/darrenkuro)           # this session only, cached in /tmp
source <(curl -fsSL tinyurl.com/darrenkuro) install   # persist on a no-root workstation
# long form: source <(curl -fsSL https://raw.githubusercontent.com/darrenkuro/home-manager/main/travel.sh)
```

`install` puts the tools in `~/.local/bin` and the configs plus a copy of the script
in `~/.local/share/dktravel`, then **overwrites** the current shell's rc (`~/.zshrc`
or `~/.bashrc`) with one line that sources that copy, after a red warning; the
original is kept as `<rc>.bak`. Later shells start offline. `travel-update`
re-fetches and reinstalls; `travel-uninstall` restores every original rc and
removes only what the kit added.

### macOS profiles

`mac` is the full personal setup. `mac-work` has the same shell and
toolchain; only the GUI side is leaner: fewer casks and App Store apps, no
Dropbox, and no BTM stubs.

The exact app and Dock inventories live in `profiles/macos.nix`, making those
choices easy to review without touching system defaults or dotfiles.

> **Important:** profiles are alternative configurations for the same macOS
> user, not isolated macOS accounts. `homebrew.onActivation.cleanup = "zap"`
> means a full `mac-work` activation removes Homebrew-managed apps absent from
> its work list. Back up or move any data you need first, and use a separate
> macOS account if browser logins, app data, and `~/Library` must be isolated.

## Config Strategies

Configs are managed two ways depending on whether the target app needs write access:

- **Nix symlinks** (`xdg.configFile`) — for read-only configs (dprint, Claude hooks/skills)
- **Copy-in-place** (`scripts/copy-files.sh`) — for configs that apps modify at runtime (VSCode settings, tmux; Claude `settings.json` gets a `jq` key-merge in `modules/apps/claude.nix`)

## Project Structure

```
.
├── flake.nix              # Entry point — machine map (user/arch/profile) +
│                          #   darwinConfigurations (`sure`), homeConfigurations (`re`)
├── darwin.nix             # macOS system: homebrew, defaults, GUI env, service imports
├── home.nix               # User env: packages, shell, activation, module imports
├── profiles/macos.nix     # Per-profile casks, App Store apps, Dock, opt-in services
├── lib/
│   ├── activation.nix     # Fail-soft activation prelude (_hm_warn)
│   ├── launchd-btm.nix    # BTM helpers: mkWrapper, mkStubInstall, stub paths
│   └── xdg-paths.nix      # XDG env vars (shared by shell + GUI scopes)
├── modules/
│   ├── apps/              # Per-app config (git, helix, starship, claude, ssh, …)
│   ├── system/            # Aliases, env vars
│   └── services/<name>/   # Self-contained services: darwin.nix
│                          #   (+ spec.nix, <Name>.app BTM stub when needed)
├── functions/             # Shell functions sourced at init (each has tag/dep guard)
├── scripts/               # Shell init chain + activation scripts + btm-patch-nix.sh + check.sh (commit gate)
├── tests/                 # functions.zsh: plain zsh tests for functions/*.sh
├── configs/               # Raw config files (starship, tmux, vscode, claude, …)
├── docs/manual-setup.md   # What still needs a human after the first switch
└── travel.sh              # Portable kit for machines without Nix (see above)
```

**Toggling a service** (e.g. polymarket): comment/uncomment its import line in
`darwin.nix`, then run `sure` — same UX
as the Homebrew cask list. Shell functions toggle via `INSTALL_TAG=()`.

## Installation

### macOS (with nix-darwin)

```bash
# 1. Install Nix (multi-user/daemon mode)
sh <(curl -L https://nixos.org/nix/install) --daemon

# 2. First-time setup (runs both nix-darwin + home-manager)
sudo -v && sudo nix --extra-experimental-features "nix-command flakes" run nix-darwin -- switch --flake ~/.config/home-manager#mac && sudo ~/.config/home-manager/scripts/btm-patch-nix.sh && exec zsh

# 3. After initial setup, use the alias for updates
re

# 4. Update Homebrew, Claude Code and every flake input; activates like step 3 when the inputs changed
upgrade
```

### Work macOS

Full bootstrap order on a fresh machine: Command Line Tools
(`xcode-select --install`) → Nix (step 1 above) → Homebrew (below) →
GitHub SSH key (below) → clone this repo to `~/.config/home-manager` →
`scripts/work-preflight.sh` → the switch command it prints. The preflight
script validates every prerequisite read-only and fails with a fix hint
instead of letting the first activation die halfway.

This configuration uses nix-darwin's Homebrew module for the work applications
(the `work` list in `profiles/macos.nix`). Homebrew is not
installed by Home Manager or nix-darwin, so install it once before the first
switch:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
brew --version
```

Read the installer prompt before confirming; on Apple Silicon it installs under
`/opt/homebrew`. If the new terminal cannot find `brew`, follow the installer’s
printed "Next steps" to add Homebrew to your shell `PATH`.

The flake includes the private `claude-config` repository over SSH. Complete
this sequence before the first switch. Replace the key path below if you use a
different key name.

```bash
# 1. Only if this Mac does not already have a GitHub SSH key: create one.
ssh-keygen -t ed25519 -C "your-github-email" -f ~/.ssh/id_ed25519

# 2. Copy the PUBLIC key. In GitHub, open Settings → SSH and GPG keys →
#    New SSH key, choose "Authentication Key", and paste it there. Then add it
#    a second time as a "Signing Key" (git signs every commit with it; see
#    git.nix) and set this machine's `sshKey` in flake.nix `machines`.
pbcopy < ~/.ssh/id_ed25519.pub

# 3. Load the PRIVATE key into the macOS SSH agent and save its passphrase
#    in Keychain. This is needed because the first Nix activation uses sudo.
#    If no agent is already available, start one for this terminal session.
if [ -z "${SSH_AUTH_SOCK:-}" ]; then eval "$(ssh-agent -s)"; fi
ssh-add --apple-use-keychain ~/.ssh/id_ed25519

# 4. Test normal GitHub access. The expected success message says GitHub does
#    not provide shell access; that is normal and confirms authentication.
ssh -T git@github.com

# 5. Test the same key is visible to the privileged process used by Nix.
sudo env SSH_AUTH_SOCK="$SSH_AUTH_SOCK" ssh -T git@github.com
```

Then run the preflight and, once every check passes, the bootstrap command it
prints (the `SSH_AUTH_SOCK` forwarding is required only for this first
privileged evaluation — it lets root use your already-unlocked SSH agent
rather than looking for a separate root GitHub key):

```bash
~/.config/home-manager/scripts/work-preflight.sh
```

After activation, `re` and `sure` automatically keep using `mac-work`.

Then log in to gh, which the repos you work in use over HTTPS (nothing hm runs
needs it; see `docs/git-auth.md`). Log in the work account first and
`darrenkuro` last, so `darrenkuro` ends up active without a switch, then run
`re` and `doctor` (its first lines say whether the repo is clean and pushed and
this machine runs what it holds):

```bash
gh auth login -h github.com -p https -w   # pedago42tirana
gh auth login -h github.com -p https -w   # darrenkuro
re && doctor
```

`doctor` runs its checks at once and prints them under four sections; `doctor hm`, `doctor accounts`,
`doctor server` or `doctor machine` runs one, `doctor quick` only the local checks (no network, under a
second), and `doctor audit` the slow scans plain `doctor` leaves out (a push URL to a work org). From then
on, `doctor <ssh-host>` (`doctor work`, `doctor work quick`) runs another machine's doctor from here.

If the `sudo env ...` command still reports `Permission denied (publickey)`,
confirm that `ssh-add -l` lists the key and that `ssh -T git@github.com` works
as your normal user. Do not add a private key to `/var/root/.ssh`.

**Note:** On macOS, nix-darwin includes home-manager as a module, so `darwin-rebuild switch` activates both system and user config together.

### Updating an external flake input

Tools/configs installed via `flake = false` inputs (`claude-config`, `claude-plugins-official`, etc.) are pinned to a specific commit in `flake.lock`. `re`/`sure` bump my own inputs (`INPUTS` in `scripts/bump-own.sh`) automatically and commit `flake.lock`; to bump an upstream one to its latest:

```bash
nix flake update claude-plugins-official
git add flake.lock
git commit -m "Bump claude-plugins-official to latest"
re   # or sure, depending on what changed
```

`upgrade` refreshes **all** inputs (nixpkgs, home-manager, plus every `flake = false` source tree) through `scripts/bump-own.sh --upstream`: it builds the new lock on this machine before committing and pushing it, and restores `flake.lock` when the build fails. For one tool, `nix flake update <name>` is faster and produces a smaller diff.

### Linux (rootless, 42 school)

```bash
# 1. Install Nix (single-user mode for rootless)
sh <(curl -L https://nixos.org/nix/install) --no-daemon

# 2. Enable flakes
mkdir -p ~/.config/nix
echo 'experimental-features = nix-command flakes' >> ~/.config/nix/nix.conf

# 3. First run
nix run home-manager -- switch --flake ~/.config/home-manager#ft

# 4. After initial setup, use the alias
re

# 5. Update flake inputs
nix flake update
```

### Linux server (hetzner)

```bash
# 1. Install Nix (multi-user; flakes enabled by default)
curl -fsSL https://install.determinate.systems/nix | sh -s -- install

# 2. Clone and first run
git clone https://github.com/darrenkuro/home-manager.git ~/.config/home-manager
nix run home-manager -- switch --flake ~/.config/home-manager#hetzner

# 3. After initial setup, use the alias
re
```

## Post-Reboot (macOS)

If `nix` is not found after a reboot, it means your current shell didn't initialize properly. Simply restart your shell:

```bash
exec zsh
```

The nix-daemon LaunchDaemon starts automatically on boot, and `/etc/zshrc` sources the Nix environment. A shell restart is usually all you need.

## Troubleshooting (macOS)

If Nix is broken after a reboot or system update, try these in order:

### 1. Nix Store Not Mounted

The most common issue. Check if `/nix/store` is empty or missing:

```bash
ls /nix/store
```

If empty, the encrypted APFS volume needs to be unlocked and mounted:

```bash
# Find the Nix Store volume device and crypto user UUID
diskutil apfs list | grep -B3 "Nix Store"
diskutil apfs listCryptoUsers <device>  # e.g. disk3s7, from the line above

# Unlock and mount with the device and crypto user UUID from above (the UUID
# changes on every Nix reinstall, so never copy one from elsewhere)
sudo security find-generic-password -s <uuid> -w | \
  sudo diskutil apfs unlockVolume <device> -stdinpassphrase -user <uuid>
```

The `darwin-store` LaunchDaemon should handle this automatically on boot. If it's failing, check the logs:

```bash
log show --predicate 'senderImagePath contains "NixStoreMount"' --last 5m
```

### 2. nix-daemon Not Running

If `nix` commands hang or fail with daemon errors:

```bash
# Check status
sudo launchctl list | grep nix

# Reload the daemon
sudo launchctl load /Library/LaunchDaemons/org.nixos.nix-daemon.plist
```

### 3. Firmlink Missing

If `/nix` doesn't exist at all (rare, usually after major macOS updates):

```bash
# Check synthetic.conf
cat /etc/synthetic.conf

# If "nix" line is missing, add it and reboot
echo 'nix' | sudo tee -a /etc/synthetic.conf
# Then reboot for the firmlink to be created
```

### 4. Shell Not Sourcing Nix

If `/nix` exists and is mounted but `nix` command not found:

```bash
# Source manually
source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh

# Or restart shell
exec zsh
```

If `/etc/zshrc` was overwritten by a macOS update, restore it:

```bash
sudo darwin-rebuild switch --flake ~/.config/home-manager#mac
```

### 5. Nuclear Option — Reinstall Nix

If nothing else works:

```bash
curl -L https://nixos.org/nix/install | sh -s -- --daemon
```

Then re-run the first-time setup command from the Installation section.

### 6. Background Item Shows Developer Name (BTM)

If System Settings → Login Items shows a background item under the developer's
name (from the codesign certificate) with a generic icon instead of the stub's
name, the stub was rewritten by the last `sure` (look for
`BTM: installing stub: <Name>.app` in its output). BTM caches the association
to the old bundle instance and won't pick up the new one until reboot:

- `BTM: stub unchanged: <Name>.app` — nothing to do, naming stays intact.
- `BTM: installing stub: <Name>.app` — the entry looks wrong until you reboot.

Stubs are only rewritten when a wrapper derivation changes (script edits or a
nixpkgs bump), so this is rare. Don't use `sfltool resetbtm` — it wipes all
BTM approvals system-wide.

If it survives a reboot, LaunchServices has a second bundle registered under
the stub's id (the unsigned `/nix/store/*-<Name>.app` source copy) and BTM is
resolving to that one. `sure` unregisters those via `btm-patch-nix.sh`; see
`.claude/btm.md` gotcha 5 for the manual check.

---

<details>
<summary>Notes</summary>

### macOS

- Zsh load order: `/etc/zshenv` → user zshenv → `/etc/zprofile` (Apple PATH) → user zprofile → `/etc/zshrc` → user zshrc → `/etc/zlogin` → user zlogin.
- nix-darwin manages system LaunchDaemons (`/Library/LaunchDaemons/org.nixos.*`) which auto-start on boot.
- Avoid managing GUI apps through Nix — browsers, Discord, etc. update too frequently and fight with Nix's immutable store.

### Rootless Linux (42)

- VSCode requires `code --no-sandbox` in rootless Nix (silently fails otherwise). This runs without sandboxing — be aware of the security implications.
- GLX is broken on 42 machines under rootless Nix. Only X11 and GTK4 rendering work. Avoid OpenGL-dependent GUI apps.
- For rootless (single-user) Nix, source: `source ~/.nix-profile/etc/profile.d/nix.sh`.

### General Nix

- Same attribute in one file = error (Nix language). Same attribute across files = merged (Home Manager behavior).
- Copying configs in place is sometimes better than symlinking — especially when the app needs to modify the file, or when the config must be available outside the Nix env.

</details>

---

## License

[MIT](LICENSE) - Darren Kuro
