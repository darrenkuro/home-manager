{ ... }: {
    # GitBadge (Finder badges on git repos; the app is built from $DEV/GitBadge, not Nix)
    # reads ~/.config/gitbadge/config. A read-only symlink into the store is fine: only the
    # host app reads the file, and it is not sandboxed (2026-12-21: a store symlink applied
    # all 29 repos with no sandbox denials). Edit configs/gitbadge/config, `re`, then apply
    # it with `open -g -a GitBadge`. Kept byte-identical to the hand-made file it replaced,
    # so `re` skips rather than fails if that file is still in the way.
    xdg.configFile."gitbadge/config".source = ../../configs/gitbadge/config;
}
