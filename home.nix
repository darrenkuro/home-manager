{ pkgs, config, tag, profile, user, homeDir, machine, lib, ... }: let
    isMac = tag == "mac";
    # Headless box: shell backbone + a hand-picked allowlist, no dev toolchains
    isServer = profile == "server";
in
{
    # ----------- Base Settings (identity comes from the flake's machine map)
    home.username = user;
    home.homeDirectory = homeDir;
    home.stateVersion = "26.05"; # Started on 25.11; raised for darwin man (hm#8723), no other defaults changed

    home.packages = with pkgs;
    [
        # Server allowlist — every machine gets these
        eza
        fd
        jq
        fzf
        bat
    ] ++
    lib.optionals ( !isServer ) [
        tokei
        rename
        wakatime-cli
        dprint # Unified formatter (nix, ts, json, md, toml, python, c/cpp, shell, rust, swift)
        nil # Nix LSP
        shfmt
        shellcheck
        mypy # Python static type checker
        uv # Python package/venv/interpreter manager (standalone; supersedes pip + virtualenv)

        # Ensure Consistency
        openssl # Apple ships LibreSSL
        gnused # Apple ships BSD-sed
        cmake
        # nerd-fonts.hack — not cached for aarch64-darwin
        # cachix — not currently needed

        # Native toolchains — the personal/work split never touches tooling
        # (profiles differ only in GUI apps); only the server profile trims it.
        clang-tools # C, C++
        asm-lsp
        asmfmt
    ] ++
    lib.optionals isMac [
        tmux # 3.7+ (Claude Code rendering fix); was brew until nixpkgs caught up
        blueutil # Bluetooth CLI (macOS has none); `btreset` cycles the radio, on the iMac over ssh

        nodejs_22 # pinned: logbook's better-sqlite3 is compiled per Node major. Bump by hand (here + drill, mdserve, polymarket), then `pnpm rebuild better-sqlite3` in logbook on each Mac
        typescript
        typescript-language-server

        pyright # Python LSP (Claude pyright-lsp plugin needs pyright-langserver)
        ruff # Python linter LSP (helix pairs it with pyright; also dprint's py formatter engine)

        python3 # the nixpkgs default, so `upgrade` moves it
        python3Packages.pip
        python3Packages.virtualenv

        darwin.trash # Replace rm (safer)

        # Docker (via Colima)
        colima # Docker replacement
        docker-client
        docker-compose
        docker-buildx

        pandoc

        # Rust: macOS only, as one set (cargo and its tools need rustc beside them)
        rustc
        cargo
        rust-analyzer
        rustfmt
        clippy
        # typst — not currently needed
        ffmpeg
        poppler-utils # PDF tools
        yt-dlp # Youtube download
        pnpm
        bun
    ];

    # ── Activation Scripts ──
    home.activation = {
        # Create XDG state/cache directories for shell history etc.
        # ($DEV only exists where development happens — not on the server)
        xdgStateDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        ${lib.optionalString ( !isServer ) ''run mkdir -p "$HOME/Documents/dev"''}
        run mkdir -p \
          "$HOME/.local/state/zsh" \
          "$HOME/.local/state/bash" \
          "$HOME/.local/state/less" \
          "$HOME/.local/state/wakatime" \
          "$HOME/.local/state/vim" \
          "$HOME/.cache/zsh"
      '';

        # Keep student code (42tirana views, profiles, data) out of WakaTime: the file paths carry learner logins.
        # One key only; the file itself holds the API key and stays out of the repo (docs/manual-setup.md).
        wakatimeExclude = lib.hm.dag.entryAfter [ "xdgStateDirs" ]
        ( lib.optionalString ( !isServer ) ''
          run ${pkgs.wakatime-cli}/bin/wakatime-cli --config "$HOME/.local/state/wakatime/.wakatime.cfg" \
            --config-write exclude='/Documents/42tirana/(views|profiles|resources)/'
        '' );

        # Copy writable configs (VSCode, tmux; alacritty + tmux-nix on ft).
        # Server skips it: no VSCode/tmux there, and nothing else needs a writable copy.
        writableConfigs = lib.hm.dag.entryAfter [ "writeBoundary" ]
        ( lib.optionalString ( !isServer ) ''
          HM="${config.home.homeDirectory}/.config/home-manager"
          XDG_CONFIG_HOME="${config.xdg.configHome}"
          HM_TAG="${lib.toUpper tag}"
          HM_NAME="${lib.toUpper machine}"

          ${builtins.readFile ./scripts/copy-files.sh}
        '' );
    };

    programs.home-manager.enable = true;
    news.display = "silent"; # read with `home-manager news`
    programs.bash = {
        enable = true;
        historyFile = "${config.home.homeDirectory}/.local/state/bash/history";
        historySize = 100000;
        historyFileSize = 100000;
    };
    programs.zsh = {
        enable = true;
        dotDir = "${config.home.homeDirectory}/.config";
        history = {
            path = "${config.home.homeDirectory}/.local/state/zsh/history";
            size = 100000;
            save = 100000;
            ignoreDups = true; # Ignore when same cmd twice in a row
            share = true; # Share across terminal
            extended = true;
        };
        envExtra = builtins.readFile ./scripts/load-nix.sh;
        profileExtra = builtins.readFile ./scripts/nix-prepend-path.sh;
        # One compinit, dumping to the XDG cache; mkdir because `tidy` clears ~/.cache
        completionInit = ''
            autoload -Uz compinit && mkdir -p "$XDG_CACHE_HOME/zsh" && compinit -d "$XDG_CACHE_HOME/zsh/zcompdump"
        '';
        initContent = lib.concatStringsSep "\n"
        (
            [ ( builtins.readFile ./scripts/source.sh ) ] ++
            lib.optionals isMac [ ( builtins.readFile ./scripts/ssh-keychain.sh ) ] ++
            lib.optionals ( machine == "ft" ) [ ( builtins.readFile ./scripts/repeat-rate.sh ) ] );
    };
    programs.direnv = { enable = true; nix-direnv.enable = true; };

    # Fonts and formatter configs are for machines that edit code; the server doesn't
    fonts.fontconfig.enable = !isServer;

    # Repo ROOT (not configs/) so the dprint VSCode extension — which scopes
    # its formatter to the discovered config's folder — covers the whole repo,
    # and plain `dprint fmt` works here without --config-discovery=global.
    xdg.configFile."dprint/dprint.json" = lib.mkIf ( !isServer ) { source = ./dprint.json; };
    # Style for dprint's clang-format exec command (see configs/clang-format)
    home.file.".clang-format" = lib.mkIf ( !isServer ) { source = ./configs/clang-format; };
    # Ghostty's terminfo compiled into ~/.terminfo so SSH sessions from Ghostty
    # (TERM=xterm-ghostty) get working keys/colors on machines that only ship
    # the definition inside the app bundle (or not at all, like ft).
    # Source vendored with `infocmp -x xterm-ghostty` — re-dump after Ghostty updates.
    home.file.".terminfo".source = pkgs.runCommandLocal "ghostty-terminfo" { } ''
        mkdir -p $out
        ${pkgs.ncurses}/bin/tic -x -o $out ${./configs/ghostty/xterm-ghostty.terminfo}
    '';
    # System vim (9.1.0327+): XDG vimrc, read only while no ~/.vimrc exists.
    # defaults.vim stops auto-loading once ANY vimrc exists — re-source it to
    # keep stock behavior; viminfo moves to XDG state (dir made in xdgStateDirs).
    xdg.configFile."vim/vimrc".text = ''
        source $VIMRUNTIME/defaults.vim
        set viminfofile=$HOME/.local/state/vim/viminfo
    '';

    imports = [
        ./modules/system/aliases.nix
        ./modules/system/env.nix
        ./modules/system/flake-inputs.nix

        ./modules/apps/starship.nix
        ./modules/apps/git.nix
        ./modules/apps/neovim.nix
        ./modules/apps/ssh.nix
    ] ++
    lib.optionals ( !isServer ) [
        ./modules/apps/helix.nix
        ./modules/apps/claude.nix
        ./modules/apps/vscode.nix
        ./modules/apps/drill.nix
    ] ++
    lib.optionals isMac [
        ./modules/system/symbolic-hotkeys.nix
        ./modules/system/wallpaper.nix
        ./modules/apps/netusage.nix
        ./modules/apps/mdserve.nix
        ./modules/apps/ghostty.nix
        ./modules/apps/app-icons.nix
        ./modules/apps/unison.nix
        ./modules/apps/alfred.nix
        ./modules/apps/ambience.nix
    ] ++
    lib.optionals ( machine == "mac" ) [
        ./modules/apps/gitbadge.nix # GitBadge is installed on the MacBook only
        ./modules/apps/logbook-backup.nix # the live Logbook database is here
        ./modules/apps/logbook-server.nix # so is its web app
    ] ++ lib.optionals ( machine == "ft" ) [ ./modules/system/linux-ft.nix ];
}
