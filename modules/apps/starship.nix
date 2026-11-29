{ ... }: {
    programs.starship = {
        enable = true;
        enableZshIntegration = true;
        enableBashIntegration = true;
        configPath = "$HM/configs/starship.toml"; # resolve at runtime so edits apply without rebuild
    };
    programs.zsh.shellAliases = { hmss = "hx $HM/modules/apps/starship.nix"; };
}
