{ tag, profile, machine, lib, ... }: let
    # Before a rebuild: pull --rebase, bump my own flake inputs (INPUTS in
    # scripts/bump-own.sh) to their pushed HEAD, commit flake.lock, push.
    # Keeps the two Macs' lock commits in one line instead of racing. Fail-soft
    # except Ctrl-C (130). Ends in `&& `: the rebuild runs only if this passed.
    bumpOwn = "$HM/scripts/bump-own.sh && ";
in
{
    programs.zsh.shellAliases = lib.mkMerge [
        # ---- server: a minimal allowlist with neovim and no helix (home.nix), so the
        # `hx $HM/…` edit aliases open nvim instead
        ( lib.mkIf ( profile == "server" ) { hx = "nvim"; } )
        ( lib.mkIf ( profile != "server" ) { cloc = "tokei"; } )

        # ---- common aliases (always enabled)
        {
            objdump = "objdump --disassembler-options=intel";
            ls = "eza --icons --ignore-glob='.DS_Store'";
            a = "hx $HM/modules/system/aliases.nix"; # Aliases (shared)

            # Faster navigation
            devg = "cd $DEV"; # dev go
            hmg = "cd $HM"; # hm go

            # DSA practice drill (open template in editor, run tests, diff vs canonical)
            practice = "$DEV/dsa-collection/practice/practice";

            ncg = "nix-collect-garbage -d";

            hmpsh = "git -C $HM add . && git -C $HM commit -m 'Auto-push' && git -C $HM push";
            hmpll = "git -C $HM pull";
        }

        # ---- mac-only aliases
        (
            lib.mkIf ( tag == "mac" ) {
                p = "hx $HM/darwin.nix";
                hm = "code $HM";
                # The trailing exec drops __HM_SESS_VARS_SOURCED: hm-session-vars.sh
                # is sourced once per process tree, so a plain `exec zsh` would keep
                # the old environment and new home.sessionVariables only show up in
                # a fresh terminal window.
                re = "ssh-add --apple-load-keychain -q 2>/dev/null; " + bumpOwn +
                "nix run home-manager -- switch --flake $HM#${machine} && exec env -u __HM_SESS_VARS_SOURCED zsh"; # HM only (no brew, system.defaults, launchd)
                # full system rebuild; the BTM patch step follows the profile's
                # enableNixBtm (profiles/macos.nix), the same flag darwin.nix uses
                # to install the stubs it patches.
                # Root borrows the user's ssh agent (SSH_AUTH_SOCK) so it can
                # fetch the private claude-config input after a bump — root has
                # no GitHub key of its own (README: work Mac bootstrap). The
                # agent empties on every login, so reload keychain-stored keys
                # first (no-op when none are stored; `ssh-add --apple-use-keychain
                # ~/.ssh/<key>` once to store).
                sure = "ssh-add --apple-load-keychain -q 2>/dev/null; " + bumpOwn +
                "sudo env SSH_AUTH_SOCK=\"$SSH_AUTH_SOCK\" darwin-rebuild switch --flake $HM#${machine}" +
                lib.optionalString ( import ../../profiles/macos.nix ).${profile}.enableNixBtm
                " && sudo $HM/scripts/btm-patch-nix.sh" +
                " && exec env -u __HM_SESS_VARS_SOURCED zsh";

                dbox = "cd $DBOX";
                hide = "chflags hidden";
                unhide = "chflags nohidden";
                rm = "echo \"☠️$YELLOW DANGEROUS CMD: using trash instread!$RESET\" && trash";
                # Campus Slack bot (42admin skill, from bocal): `slack lookup <login>`,
                # `slack send --to <login> --text - < msg.txt [--dry-run]`
                slack = "$HOME/.config/claude/skills/42admin/scripts/slack";
                # `mdserve` is installed as a real binary via modules/apps/mdserve.nix
                # `netusage` is installed as a real binary via modules/apps/netusage.nix
                nu = "netusage"; # short form
                remoteon = "sudo systemsetup -setremotelogin on";
                remoteoff = "sudo systemsetup -setremotelogin off";
                ytd = "yt-dlp -t mp4 --cookies-from-browser brave";
                kotr = "nix-shell -p whisper-cpp --run 'whisper-stream -m $HOME/.local/share/whisper-cpp/ggml-large-v3-turbo.bin -l ko -tr'";
                # On-demand tools: nothing is installed, the tool is fetched when run (`kotr` above
                # does it through Nix). `pnpm dlx <pkg>` is the same for npm packages: it installs the
                # package into a temporary environment in pnpm's cache ($XDG_CACHE_HOME/pnpm/dlx,
                # reused until it expires or `tidy` clears ~/.cache), runs its command once and leaves
                # no global install, nothing on PATH and nothing in any project. `@3` pins the major
                # version, so each fresh fetch is the newest 3.x. A package's install scripts do not
                # run unless named with --allow-build. Right for a CLI used a few times a year; a tool
                # an editor, hook or script needs at once belongs in home.nix.
                clasp = "pnpm dlx @google/clasp@3"; # Google Apps Script CLI; its token: $clasp_config_auth (lib/xdg-paths.nix)
            } )

        # ---- linux-only aliases (ft + hetzner)
        (
            lib.mkIf ( tag == "linux" ) {
                re = "home-manager switch --flake $HM#${machine} && exec env -u __HM_SESS_VARS_SOURCED zsh";
            } )

        # ---- ft-only quirks (42 school box)
        (
            lib.mkIf ( machine == "ft" ) {
                p = "hx $HM/modules/system/linux-ft.nix"; # ft platform file (placeholder)
                hm = "code --no-sandbox $HM";

                code = "code --no-sandbox"; # VSCode requires --no-sandbox to run in nix env on 42
            } )
    ];

    # README badge copiers; the server has no clipboard tool
    imports = lib.optionals ( profile != "server" ) [ ./aliases-cp.nix ];
}
