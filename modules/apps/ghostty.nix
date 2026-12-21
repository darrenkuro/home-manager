{ ... }: {
    # Writes ~/.config/ghostty/config.ghostty, the default name since Ghostty 1.2 (the old
    # extensionless `config` still loads, but the docs name only this one).
    # We only manage the config file, not the binary — Ghostty.app is installed
    # separately in /Applications, so no `programs.ghostty` (which would pull the
    # Nix package). Read-only symlink into the store; edit configs/ghostty/config.ghostty
    # then `re` to apply.
    xdg.configFile."ghostty/config.ghostty".source = ../../configs/ghostty/config.ghostty;

    programs.zsh.shellAliases = { hmghost = "hx $HM/configs/ghostty/config.ghostty"; };
}
