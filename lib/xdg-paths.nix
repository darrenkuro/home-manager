# Single source of truth for XDG-style env vars.
#
# Two consumers need the same set of paths but interpret strings differently:
#   - `home.sessionVariables` (shell-sourced) expects "$HOME/..." literals.
#   - `launchd.user.envVariables` (plist-loaded) expects absolute paths.
#
# Both call this with the appropriate `home` value:
#   import ./xdg-paths.nix { home = "$HOME"; }            # shell
#   import ./xdg-paths.nix { home = "/Users/darrenlu"; }  # launchd
{ home }: {
    # ── XDG Base Directories ──
    XDG_CONFIG_HOME = "${home}/.config";
    XDG_CACHE_HOME = "${home}/.cache";
    XDG_DATA_HOME = "${home}/.local/share";
    XDG_STATE_HOME = "${home}/.local/state";

    # ── XDG Overrides (keep $HOME clean) ──
    WAKATIME_HOME = "${home}/.local/state/wakatime";
    CLAUDE_CONFIG_DIR = "${home}/.config/claude";
    NPM_CONFIG_USERCONFIG = "${home}/.config/npm/npmrc";
    npm_config_cache = "${home}/.cache/npm"; # lowercase: npm reads npm_config_* case-insensitively, but prebuild-install (native-module binaries under pnpm) only checks this exact spelling
    CARGO_HOME = "${home}/.local/share/cargo";
    RUSTUP_HOME = "${home}/.local/share/rustup"; # unused (Rust via Nix); set so a future rustup install can't scatter ~/.rustup
    # uv: cache/config honor XDG_CACHE_HOME/XDG_CONFIG_HOME, but the data dir ignores
    # XDG_DATA_HOME (astral-sh/uv#9985) — pin Python installs + tools so they don't land
    # in ~/Library/Application Support on macOS.
    UV_PYTHON_INSTALL_DIR = "${home}/.local/share/uv/python";
    UV_TOOL_DIR = "${home}/.local/share/uv/tools";
    UV_NO_MODIFY_PATH = "1"; # Nix owns PATH via sessionPath — never let uv edit a shell rc
    COPILOT_HOME = "${home}/.config/copilot"; # Copilot CLI ≥1.0.40 (1.0 dropped XDG support; this is the supported override)
    DOCKER_CONFIG = "${home}/.config/docker";
    ANDROID_USER_HOME = "${home}/.local/share/android";
    BUNDLE_USER_HOME = "${home}/.local/share/bundle";
    GEM_HOME = "${home}/.local/share/gem";
    GEM_SPEC_CACHE = "${home}/.cache/gem/specs"; # remote spec index (~25MB); governed by this var, not GEM_HOME
    RBENV_ROOT = "${home}/.local/share/rbenv";
    DOTNET_CLI_HOME = "${home}/.local/share";
    NUGET_PACKAGES = "${home}/.local/share/NuGet/packages";
    DOTNET_CLI_TELEMETRY_OPTOUT = "1";
    MPLCONFIGDIR = "${home}/.config/matplotlib";
    PKUSEG_HOME = "${home}/.local/share/pkuseg"; # spaCy Chinese segmentation models
    ANSIBLE_HOME = "${home}/.local/share/ansible"; # ansible-core ≥2.14: root of ~/.ansible (tmp, collections, roles, galaxy cache)
    clasp_config_auth = "${home}/.config/google/clasprc.json"; # clasp (Apps Script CLI) login token, beside the service-account key; lowercase is clasp's own spelling

    # ── Tools ──
    PNPM_HOME = "${home}/Library/pnpm";
}
