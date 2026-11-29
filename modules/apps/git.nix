{ lib, pkgs, sshKey, ... }: {
    home.packages = with pkgs;
    [ gh ]; # git itself comes from programs.git

    programs.git = {
        enable = true;
        # configs/gitignore is the single source: raw-fetched by travel.sh too
        ignores = lib.filter ( l: l != "" && !lib.hasPrefix "#" l )
        ( lib.splitString "\n" ( builtins.readFile ../../configs/gitignore ) );

        settings = {
            user.name = "darrenkuro";
            user.email = "odon5ht@gmail.com";
            user.signingKey = "~/.ssh/${sshKey}.pub"; # per machine, from flake.nix `machines`
            gpg.format = "ssh";
            commit.gpgsign = "true";
            core.editor = "nvim";
            color.ui = "auto";
            init.defaultBranch = "main";
            # github.com auth follows gh's active account (`gh auth switch`); "" drops osxkeychain
            credential."https://github.com".helper = [
                ""
                "!${pkgs.gh}/bin/gh auth git-credential"
            ];
        };
    };

    programs.zsh.shellAliases = {
        hmgit = "hx $HM/modules/apps/git.nix";

        gi = "git-init";
        gpa = "git add -A && git commit -m \"Update\" && git push";
        gm = "git commit -m";
        gd = "git diff";
        gma = "git add -A && git commit -m";
        gch = "git checkout";
        gs = "git status";
        gp = "git push";
        ga = "git add -A";
        gpl = "git push --force-with-lease";
        gcl = "git clone";
        gchp = "gh pr checkout";
    };
}
