# nix-darwin system-level macOS config.
#
# Handles (requires sudo via darwin-rebuild, alias `sure`):
#   - Homebrew packages (brews, casks, masApps)
#   - macOS system defaults (Dock, Finder, Trackpad, etc.)
#   - GUI environment variables (launchd.user.envVariables)
#   - Service imports — launchd daemons/agents + BTM stubs live in
#     modules/services/<name>/darwin.nix (see imports list below)
#
# home-manager handles (no sudo, alias `re`):
#   - Nix packages in ~/
#   - Shell config, aliases, env vars
#   - XDG dotfiles and app configs
#
{ config, lib, profile, user, homeDir, ... }: let
    profiles = import ./profiles/macos.nix;
    selected = profiles.${profile} or ( throw "Unknown macOS profile: ${profile}" );
    act = import ./lib/activation.nix { inherit lib; };
in
{
    # ── Services — comment out to disable; profile-dependent ones gate on the
    # catalogue booleans in profiles/macos.nix ──
    imports = [
        # ./modules/services/polymarket/darwin.nix
    ]
    # BTM takeover of the Nix daemons (named, icon-grouped Login Items).
    # Work profile keeps a plain darwin-store daemon instead — nix-darwin
    # deletes any org.nixos.* plist a generation stops declaring, and the
    # installer's original is gone once the takeover has run once.
     ++ ( if selected.enableNixBtm
        then
            [ ./modules/services/nix-daemon/darwin.nix ]
        else
            [ ./modules/services/nix-daemon/store-mount.nix ] )
    # 42 Tirana pull (refresh, clone, check): parked until the schedule is picked (2026-12-12).
    # ++ lib.optional selected.alwaysOn ./modules/services/tirana-pull/darwin.nix
    # Locations API → sheet archive (the API keeps only days of history).
     ++ lib.optional selected.alwaysOn ./modules/services/locations-archive/darwin.nix;

    # Nix settings
    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    # Root-owned store maintenance (launchd, default schedule: Sun 03:15 / 04:15).
    # `sure` creates root-owned system generations that `tidy`'s unprivileged
    # nix-collect-garbage silently skips — this GC is the only thing that prunes them.
    nix.gc = { automatic = true; options = "--delete-older-than 14d"; };
    nix.optimise.automatic = true; # hardlink duplicate store files (nix.settings.auto-optimise-store is known to corrupt the store)

    # ── Homebrew ──
    homebrew = {
        enable = true;
        onActivation = {
            cleanup = "zap"; # Remove unlisted packages
            autoUpdate = false; # Don't `brew update` on rebuild (use `brew update` explicitly)
            upgrade = false; # Don't auto-upgrade — apps self-update or `brew upgrade` manually
            # sudo scrubs the env (only PATH/HOME survive); without XDG_CONFIG_HOME
            # brew's tap-trust store falls back to scattering ~/.homebrew
            extraEnv.XDG_CONFIG_HOME = "${homeDir}/.config";
        };
        casks = selected.casks;
        masApps = selected.masApps;
    };

    # Fail-soft prelude (defines _hm_warn) — extraActivation is the earliest
    # user hook in the assembled activate script, so every later step
    # (homebrew override, defaults, BTM stubs) can use it.
    system.activationScripts.extraActivation.text = act.prelude;

    # Override nix-darwin's homebrew step: a dead cask/masApps id makes
    # `brew bundle` exit non-zero, which under the script-wide `set -e` used
    # to abort activation before home-manager and BTM patching ran. Reuses the
    # module's own brewBundleCmd (internal option — a rename in nix-darwin
    # fails loudly at eval, not silently at runtime).
    system.activationScripts.homebrew.text = lib.mkForce ''
        # Homebrew Bundle (fail-soft)
        echo >&2 "Homebrew bundle..."
        if [ -f "${config.homebrew.prefix}/bin/brew" ]; then
          ${act.failSoft "brew bundle"
    ( config.homebrew.onActivation.brewBundleCmd { onlyCheck = false; } )}
        else
          _hm_warn "Homebrew is not installed; skipped brew bundle"
        fi
    '';

    # sudo via Touch ID — written to /etc/pam.d/sudo_local, which macOS
    # updates leave alone (unlike pam.d/sudo). Enrollment itself is
    # per-machine (Secure Enclave); see docs/manual-setup.md.
    security.pam.services.sudo_local.touchIdAuth = true;

    # ── Power — always-on profiles never sleep the system (display still sleeps
    # and locks). Each option runs `systemsetup` with its output discarded, so
    # check `pmset -g` (sleep 0, disksleep 0, womp 1, autorestart 1) and
    # `systemsetup -getrestartfreeze` after `sure` ──
    power = lib.mkIf selected.alwaysOn {
        sleep.computer = "never";
        sleep.harddisk = "never";
        sleep.allowSleepByPowerButton = false; # a stray press can't park it
        restartAfterPowerFailure = true;
        restartAfterFreeze = true;
    };
    networking.wakeOnLan.enable = lib.mkIf selected.alwaysOn true;
    # No unattended macOS-update reboots — they'd kill long-lived sessions
    system.defaults.SoftwareUpdate.AutomaticallyInstallMacOSUpdates = lib.mkIf selected.alwaysOn
    false;

    # macOS system defaults (declarative)
    system.defaults = {
        # ── NSGlobalDomain ──
        NSGlobalDomain = {
            AppleInterfaceStyle = "Dark";
            ApplePressAndHoldEnabled = false; # Key repeat instead of accent popup
            InitialKeyRepeat = 15; # Default 25
            KeyRepeat = 2; # Default 6
            "com.apple.trackpad.scaling" = 3.0;
            NSAutomaticPeriodSubstitutionEnabled = false;
            NSAutomaticQuoteSubstitutionEnabled = false; # Keep "" straight
            NSAutomaticDashSubstitutionEnabled = false; # Keep -- as typed
        };

        # ── Dock ──
        dock = {
            autohide = true;
            show-recents = false;
            tilesize = 61;
            show-process-indicators = true;
            wvous-br-corner = 1; # Disabled hot corner
            persistent-apps = selected.dockApps;
        };

        # ── Finder ──
        finder = {
            FXPreferredViewStyle = "clmv"; # Column view
            ShowPathbar = true;
            ShowStatusBar = false;
        };

        # ── Trackpad ──
        trackpad = {
            Clicking = true; # Tap to click
            TrackpadThreeFingerDrag = false;
            TrackpadThreeFingerTapGesture = 2; # Look up & data detectors
        };

        # ── Screenshots ──
        # A macOS bug (possibly Dropbox-triggered) intermittently deletes the
        # show-thumbnail key; pinning it here means every `sure` restores it.
        screencapture.show-thumbnail = true;

        # ── Menu Bar Clock ──
        menuExtraClock = {
            ShowAMPM = true;
            ShowDayOfWeek = true;
            ShowSeconds = true;
            IsAnalog = false;
        };
    };

    # Post-activation: settings not in nix-darwin + BTM agent patching.
    # Each block is fail-soft; act.summary recaps warnings at the very end.
    system.activationScripts.postActivation.text = lib.mkMerge [
        ( act.failSoft "macOS defaults (post-activation)" ''
    # ── macOS defaults not in nix-darwin ──
    /usr/bin/defaults write -g NSRecentDocumentsLimit 0
    /usr/bin/defaults write -g AppleMeasurementUnits -string "Centimeters"
    /usr/bin/defaults write -g AppleMetricUnits -int 1
    /usr/bin/defaults write -g AppleTemperatureUnit -string "Celsius"
    /usr/bin/defaults write -g "com.apple.mouse.scaling" -float 3
    /usr/bin/defaults write -g "com.apple.sound.beep.feedback" -int 0
    /usr/bin/defaults write -g "com.apple.sound.beep.flash" -int 0

    # Finder: custom window target
    /usr/bin/defaults write com.apple.finder NewWindowTarget -string "PfLo"
    /usr/bin/defaults write com.apple.finder NewWindowTargetPath -string "file://${homeDir}/${selected.finderStartFolder}/"
    /usr/bin/defaults write com.apple.finder ShowHardDrivesOnDesktop -bool false
    /usr/bin/defaults write com.apple.finder ShowExternalHardDrivesOnDesktop -bool true
    /usr/bin/defaults write com.apple.finder ShowRemovableMediaOnDesktop -bool true

    # Trackpad: force touch and click settings
    /usr/bin/defaults write com.apple.AppleMultitouchTrackpad TrackpadRightClick -int 1
    /usr/bin/defaults write com.apple.AppleMultitouchTrackpad ForceSuppressed -int 1
    /usr/bin/defaults write com.apple.AppleMultitouchTrackpad ActuationStrength -int 0
    /usr/bin/defaults write com.apple.AppleMultitouchTrackpad FirstClickThreshold -int 0
    /usr/bin/defaults write com.apple.AppleMultitouchTrackpad SecondClickThreshold -int 0
  '' )
        act.summary
    ];

    # User (needed for home-manager integration to infer home.homeDirectory)
    users.users.${user} = { name = user; home = homeDir; };

    # Required for user-level options (launchd.user.agents, system.defaults.dock, etc.)
    system.primaryUser = user;

    # GUI env vars — single source of truth lives in lib/xdg-paths.nix.
    # Shell-only vars (HISTFILE, color codes, DBOX/DEV/HM,
    # NODE_REPL_HISTORY, PYTHON_HISTORY, HOMEBREW_NO_ENV_HINTS) stay in
    # modules/system/env.nix since GUI apps don't need them.
    launchd.user.envVariables = import ./lib/xdg-paths.nix { home = homeDir; };

    # nix-darwin state version
    system.stateVersion = 5;
}
