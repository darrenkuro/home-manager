# macOS profile catalogue.
#
# Keep all GUI application choices in one place.  The profile selected by the
# flake determines the casks, App Store apps, Dock, Finder start folder, and
# opt-in services.  This file intentionally contains no credentials or app
# preferences: those stay in the app-specific Home Manager modules.
{
    personal = {
        casks = [
            "alfred"
            "anki"
            "brave-browser"
            "claude"
            "daisydisk"
            "discord"
            "dropbox"
            "font-carlito" # Google's metric-compatible substitute for Microsoft's Calibri
            "font-hack-nerd-font" # editor.fontFamily in configs/vscode-settings.jsonc
            "ghostty"
            "nordvpn"
            # "notion" # parked 2026-12-16 (used in the browser only, so its links open there). cleanup = "zap" removes the app and its data when unlisted.
            "obs"
            "obsidian"
            "sf-symbols"
            "slack"
            "spotify"
            # "steam" # parked 2026-10-31 (no games installed); uncomment + `sure` to play again. cleanup = "zap" removes the client, ~/Library/Application Support/Steam and the steamclean agent when unlisted.
            "tailscale-app" # mesh VPN joining personal+work Macs into one tailnet; route git through the work Mac to satisfy GitHub's IP allowlist
            "visual-studio-code"
            # "pearcleaner"
        ];

        masApps = {
            "Developer" = 640199958;
            "Final Cut Pro" = 424389933;
            "iA Writer" = 775737590;
            "Mirror Magnet" = 1563698880;
            "Numbers" = 361304891;
            "OmniFocus 3" = 1346203938;
            "Pages" = 361309726;
            "Xcode" = 497799835;
            "Yoink" = 457622435;
        };

        dockApps = [
            "/System/Applications/Mail.app"
            "/System/Applications/Calendar.app"
            "/System/Cryptexes/App/System/Applications/Safari.app"
            "/Applications/Brave Browser.app"
            "/Applications/OmniFocus.app"
            "/Applications/Anki.app"
            "/Applications/Ghostty.app"
            "/Applications/Visual Studio Code.app"
            "/System/Applications/Utilities/Activity Monitor.app"
            "/System/Applications/System Settings.app"
        ];

        finderStartFolder = "Dropbox";
        enableNixBtm = true;
        alwaysOn = false;
    };

    # Same tooling as personal (home.nix ships the full toolchain to every
    # profile); only the GUI app list differs — no personal media, study,
    # gaming, cloud-sync or consumer App Store software.
    work = {
        casks = [
            "alfred"
            "brave-browser"
            "claude"
            "font-hack-nerd-font" # editor.fontFamily in configs/vscode-settings.jsonc
            "ghostty"
            # "notion"
            "slack"
            "tailscale-app" # mesh VPN joining personal+work Macs into one tailnet; this Mac acts as the egress for GitHub's IP allowlist
            "visual-studio-code"
        ];

        masApps = { "Trello" = 1278508951; "Yoink" = 457622435; };

        dockApps = [
            "/Applications/Brave Browser.app"
            "/Applications/Trello.app"
            "/Applications/Slack.app"
            "/Applications/Ghostty.app"
            "/Applications/Visual Studio Code.app"
            "/System/Applications/Utilities/Activity Monitor.app"
            "/System/Applications/System Settings.app"
        ];

        finderStartFolder = "Documents/Work";
        # No BTM stubs/codesigning; `sure` skips btm-patch-nix.sh here too.
        # The store volume IS encrypted here as well (installer default), so
        # darwin.nix still declares a plain darwin-store unlock daemon.
        enableNixBtm = false;
        # Desk Mac that stays on: no system sleep, wake for network, restart
        # after a power cut — it runs scheduled jobs (the locations-archive agent).
        alwaysOn = true;
    };
}
