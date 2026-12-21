{ lib, pkgs, sshKey, ... }: let
    ghBin = "${pkgs.gh}/bin/gh";
    # the work account's token by name; gh's active account where that account is not logged in
    workHelper = "!f() { test $1 = get && t=$(${ghBin} auth token --user pedago42tirana 2>/dev/null) && echo username=pedago42tirana && echo password=$t || exec ${ghBin} auth git-credential $@; }; f";
    workOrgs = [ "42pedago" "42learners" ];
    # git runs git-remote-readonly for a readonly:// URL: it refuses, so nothing is sent
    readonlyRemote = pkgs.writeShellScriptBin "git-remote-readonly" ''
        echo "push blocked: ''${2#*://} is a read-only work org (fetch and clone only; see docs/git-auth.md)" >&2
        exit 1
    '';
in
{
    home.packages = with pkgs;
    [ gh readonlyRemote ]; # git itself comes from programs.git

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
            # GitHub remotes are HTTPS through gh (why: docs/git-auth.md); "" drops osxkeychain
            credential."https://github.com".helper = [ "" "!${ghBin} auth git-credential" ];
            # the work orgs get the work token whichever account is active: git picks the helper by URL prefix
            credential."https://github.com/42pedago".helper = [ "" workHelper ];
            credential."https://github.com/42learners".helper = [ "" workHelper ];
            # the work orgs are read-only: a push to them is rewritten to readonly://, which refuses
            url = lib.listToAttrs
            (
                map
                ( org: {
                        name = "readonly://github.com/${org}/";
                        value.pushInsteadOf = map ( pre: "${pre}${org}/" ) [
                            "https://github.com/"
                            "git@github.com:"
                            "ssh://git@github.com/"
                        ];
                    } ) workOrgs );
        };
    };

    # HTTPS git needs a live gh login, which no build can do for you: warn on every switch instead
    home.activation.ghAuthCheck = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if ! out=$(${ghBin} auth status --hostname github.com 2>&1); then
      warnEcho "gh: github.com login failed, so HTTPS git fails here. Over SSH the keychain may be locked (the login shell unlocks it); else run: gh auth login -h github.com -p https -w"
      printf '%s\n' "$out" | grep -E 'Failed to log in|not logged' | while read -r line; do warnEcho "gh: $line"; done
    fi
  '';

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
