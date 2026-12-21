# Links every flake input's source into the generation (~/.local/share/hm-inputs/<name>).
# Why: nix-gc and `tidy` delete store paths no kept generation references, and inputs are
# build-time only, so they were deleted weekly: nil (VS Code's Nix LSP) then asked to fetch
# nix-darwin, and the next `re` downloaded nixpkgs again (~40 MB). Now the current
# generation keeps the exact `flake.lock` versions. Cost: ~230 MB once (nixpkgs is 209 MB);
# a second set only briefly after an input update, until the old generation ages out.
{ lib, flakeInputs, ... }: {
    xdg.dataFile = lib.mapAttrs'
    ( name: input: lib.nameValuePair "hm-inputs/${name}" { source = input.outPath; } ) flakeInputs;
}
