{
  description = "Darren's Home Manager";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    claude-plugins-official = {
      url = "github:anthropics/claude-plugins-official";
      flake = false;
    };
    remotion-skills = {
      url = "github:remotion-dev/skills";
      flake = false;
    };
    claude-config = {
      url = "git+ssh://git@github.com/darrenkuro/claude-config";
      flake = false;
    };
    # 42 Tirana staff toolkit (the 42admin skill lives in its .claude/skills) — its own
    # repo so it can be handed over
    bocal = {
      url = "git+ssh://git@github.com/darrenkuro/42tirana-bocal";
      flake = false;
    };
    # coding-drill runner (modules/apps/drill.nix); the data lives in logbook
    drill = {
      url = "git+ssh://git@github.com/darrenkuro/drill";
      flake = false;
    };
  };

  outputs = inputs @ {
    nixpkgs,
    nix-darwin,
    home-manager,
    claude-plugins-official,
    remotion-skills,
    claude-config,
    bocal,
    drill,
    ...
  }: let
    lib = nixpkgs.lib;
    hmExtraArgs = {
      inherit claude-plugins-official remotion-skills claude-config bocal drill;
      # every input, so modules/system/flake-inputs.nix can keep their sources from GC
      flakeInputs = builtins.removeAttrs inputs [ "self" ];
    };

    # Machine identity — the single source of truth. Every target below and
    # every module arg (user, homeDir, tag, profile) derives from this map.
    # sshKey — basename under ~/.ssh; one key per machine (never copied between
    # them), used for both GitHub auth and commit signing (see git.nix).
    machines = {
      mac = { system = "aarch64-darwin"; tag = "mac"; profile = "personal"; user = "darrenlu"; sshKey = "id_rsa"; };
      mac-work = { system = "aarch64-darwin"; tag = "mac"; profile = "work"; user = "darrenlu"; sshKey = "id_ed25519"; };
      ft = { system = "x86_64-linux"; tag = "linux"; profile = "personal"; user = "dlu"; sshKey = "id_ed25519"; };
      hetzner = { system = "x86_64-linux"; tag = "linux"; profile = "server"; user = "deploy"; sshKey = "id_ed25519"; };
    };

    isDarwin = m: lib.hasSuffix "darwin" m.system;
    specialArgsFor = m:
      hmExtraArgs
      // {
        inherit (m) tag profile user sshKey machine;
        homeDir = if isDarwin m then "/Users/${m.user}" else "/home/${m.user}";
      };

    # nix-darwin system + embedded HM (used by `sure`)
    mkDarwin = m:
      nix-darwin.lib.darwinSystem {
        inherit (m) system;
        specialArgs = specialArgsFor m;
        modules = [
          ./darwin.nix
          home-manager.darwinModules.home-manager
          {
            nixpkgs.config.allowUnfree = true;
            home-manager.useGlobalPkgs = true;
            # false = install into ~/.nix-profile, same as standalone `re`. With
            # true, packages go to /etc/profiles/per-user and every `sure`
            # uninstalls them from ~/.nix-profile while every `re` reinstalls
            # them — paths cached by apps (VS Code's shell) break on each flip.
            home-manager.useUserPackages = false;
            home-manager.extraSpecialArgs = specialArgsFor m;
            home-manager.users.${m.user} = import ./home.nix;
          }
        ];
      };

    # Standalone HM — used by `re` for fast user-only rebuilds (no sudo,
    # no brew/system changes).
    mkHome = m:
      home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          inherit (m) system;
          config.allowUnfree = true;
        };
        extraSpecialArgs = specialArgsFor m;
        modules = [./home.nix];
      };
    # Machine key doubles as `machine` in specialArgs — gates one-machine quirks
    # (ft's chroot-nix plumbing) and names the flake target in `re`/`sure`.
    # Not `name`: that would shadow the HM submodule's own `name` arg (the
    # username) and break the nix-darwin integration.
    withName = lib.mapAttrs (n: m: m // { machine = n; }) machines;
  in {
    darwinConfigurations = lib.mapAttrs (_: mkDarwin) (lib.filterAttrs (_: isDarwin) withName);
    homeConfigurations = lib.mapAttrs (_: mkHome) withName;
  };
}
