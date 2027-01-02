# Claude Code configuration — skills, hooks, CLAUDE.md
#
# Cross-platform: imported on both macOS and Linux.
{
    config,
    lib,
    pkgs,
    profile,
    claude-plugins-official,
    # remotion-skills, # parked with its `paths` entry in mergedSkills below
    claude-config,
    bocal,
    ...
}: let
    claudeConfigDir = ../../configs/claude;

    # Plugins with skills/ dirs to copy directly
    skillPlugins = [
        "frontend-design"
        # "claude-code-setup" # off 2026-12-20: claude-automation-recommender never used
        # "claude-md-management" # off 2026-12-20: claude-md-improver overlaps wrap-up
        "skill-creator"
    ];

    # Plugins with commands/ dirs to convert to skills format
    commandPlugins = [
        # "claude-md-management" # off 2026-12-20: revise-claude-md overlaps wrap-up
        "commit-commands"
    ];

    # Plugins extracted as hm-managed skills (disable these in Claude Code)
    hmManagedPlugins = lib.unique ( skillPlugins ++ commandPlugins );

    # Required plugins that must remain installed via Claude Code
    requiredPlugins = [
        "typescript-lsp"
        "swift-lsp"
        "rust-analyzer-lsp"
        "clangd-lsp"
        "pyright-lsp"
        "context7"
        "explanatory-output-style"
        # "learning-output-style" # off 2026-12-20: explanatory alone is enough; disable it in Claude too
    ]
    # The work iMac has no Dropbox
     ++ lib.optionals ( profile != "work" ) [ "dropbox" ];

    # hm-managed hooks by event — reconciled into settings.json by claudeSettings
    # below, keyed by command path so user-added hooks survive every rebuild
    hmHooks = {
        SessionStart = [
            {
                # Starts `logbook update` in the background twice a day; one line when payments wait to be filed, else nothing (no tokens)
                matcher = "startup";
                hooks = [
                    {
                        type = "command";
                        command = "~/.config/claude/hooks/payments-waiting.sh";
                        timeout = 5;
                    }
                ];
            }
        ];
        PreToolUse = [
            {
                matcher = "Read|Edit|Write|Bash|Grep";
                hooks = [
                    { type = "command"; command = "~/.config/claude/hooks/protect-env.sh"; }
                ];
            }
            {
                # Private keys (SSH, PEM, age) are used through ssh, never read
                matcher = "Read|Edit|Write|Bash|Grep";
                hooks = [
                    { type = "command"; command = "~/.config/claude/hooks/protect-keys.sh"; }
                ];
            }
            {
                # Rebuilds (re/sure/switch) are manual-only — agents must ask
                matcher = "Bash";
                hooks = [
                    { type = "command"; command = "~/.config/claude/hooks/block-rebuild.sh"; }
                ];
            }
            {
                # Slack bot messages are sent by the user only — agents preview (--dry-run);
                # file tools too, so a send call can't be written into a script to run later
                matcher = "Bash|Write|Edit|MultiEdit|NotebookEdit";
                hooks = [
                    { type = "command"; command = "~/.config/claude/hooks/block-slack-send.sh"; }
                ];
            }
            {
                matcher = "Skill";
                hooks = [
                    {
                        type = "command";
                        command = "~/.config/claude/hooks/skill-standards-gate.sh";
                    }
                ];
            }
        ];
        PostToolUse = [
            {
                # Format the edited file when its repo has a dprint config
                matcher = "Edit|Write|MultiEdit";
                hooks = [
                    { type = "command"; command = "~/.config/claude/hooks/format-on-edit.sh"; }
                ];
            }
        ];
    };
    # One jq assignment per event: keep foreign entries, replace hm-owned ones
    mergeHmHooks = lib.concatMapStringsSep "\n      | " ( event: let
            entries = hmHooks.${event};
            notHm = lib.concatMapStringsSep " and "
            ( h: ''.command != "${( builtins.head h.hooks ).command}"'' ) entries;
        in
        ''.hooks.${event} = ([ (.hooks.${event} // [])[]
          | select((.hooks // []) | all(${notHm})) ]
        + ${builtins.toJSON entries})'' ) ( builtins.attrNames hmHooks );

    # Extract skill-only plugins from the official repo into a flat skills directory
    officialSkills = pkgs.runCommand "claude-official-skills" { } ''
    mkdir -p $out

    # Copy skills/ directories
    ${lib.concatMapStringsSep "\n"
    ( p: "cp -r ${claude-plugins-official}/plugins/${p}/skills/* $out/" ) skillPlugins}

    # Convert commands to skills format (commands/*.md → <name>/SKILL.md)
    ${lib.concatMapStringsSep "\n" ( p: ''
        for cmd in ${claude-plugins-official}/plugins/${p}/commands/*.md; do
          name=$(basename "$cmd" .md)
          mkdir -p "$out/$name"
          cp "$cmd" "$out/$name/SKILL.md"
        done
      '' ) commandPlugins}
  '';

    # Upstream skill sets are consumed as-is (flake inputs, bumped by `nix flake
    # update`); anything we'd customise is a separate skill in claude-config,
    # never a vendored fork. A same-named dir in claude-config still shadows.
    # bocal is the 42 Tirana staff toolkit (42admin skill) in its own hand-over-able repo.
    mergedSkills = pkgs.symlinkJoin {
        name = "claude-config-skills-merged";
        paths = [
            ( claude-config + "/skills" )
            ( bocal + "/.claude/skills" )
            officialSkills
            # Parked 2026-12-18 (no video work since 2026-06): to load the remotion-* skills again,
            # uncomment this entry and the `remotion-skills` argument at the top.
            # ( remotion-skills + "/skills" )
        ];
    };
in
{
    # Claude Code binary — native install, self-updating, deliberately outside Nix
    # (~/.local/bin/claude + ~/.local/share/claude). Bootstraps once if missing;
    # the binary handles its own updates afterwards.
    home.activation.claudeInstall = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [[ ! -x "$HOME/.local/bin/claude" ]]; then
      echo "Installing Claude Code (native installer)..."
      PATH="${lib.makeBinPath [
        pkgs.curl
        pkgs.bash
    ]}:$PATH:/usr/bin:/bin" ${pkgs.bash}/bin/bash -c \
        'curl -fsSL https://claude.ai/install.sh | bash' \
        || echo "⚠ Claude Code install failed — run manually: curl -fsSL https://claude.ai/install.sh | bash"
    fi
  '';

    xdg.configFile = {
        "claude/CLAUDE.md".source = claudeConfigDir + "/CLAUDE.md";
        "claude/skills".source = mergedSkills;
        "claude/hooks".source = claude-config + "/hooks";
    };

    # settings.json — owned by Claude Code (writable, never symlinked); hm injects
    # env.DISABLE_AUTOUPDATER (binary self-updates were flaky over the 215MB native
    # download; `upgrade` (functions/upgrade.sh) runs `claude update` instead and
    # `tidy` prunes the old versions), env.FORCE_AUTOUPDATE_PLUGINS
    # (DISABLE_AUTOUPDATER also turns off plugin auto-update; this re-enables just
    # plugins, which froze from June to October) and cleanupPeriodDays=36500
    # (~100y — the 30-day default silently deletes session transcripts under
    # ~/.config/claude/projects at startup; we keep them), and reconciles its own
    # hook entries per event (matched by hook command path) while preserving all other
    # keys and any user-added hooks.
    home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    settings="${config.xdg.configHome}/claude/settings.json"
    mkdir -p "$(dirname "$settings")"
    # Seed with empty object if missing
    if [[ ! -f "$settings" ]]; then
      echo '{}' > "$settings"
    fi
    ${pkgs.jq}/bin/jq '. * {"cleanupPeriodDays":36500,"env":{"DISABLE_AUTOUPDATER":"1","FORCE_AUTOUPDATE_PLUGINS":"1"}}
      | ${mergeHmHooks}' \
      "$settings" > "$settings.tmp" \
      && mv "$settings.tmp" "$settings"
  '';

    # Validate Claude Code plugin configuration
    home.activation.claudePlugins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    settings="${config.xdg.configHome}/claude/settings.json"
    if [ -f "$settings" ]; then
      # Plugins now managed as hm skills — warn if still enabled
      dupes=""
      for plugin in ${lib.concatStringsSep " " hmManagedPlugins}; do
        if ${pkgs.gnugrep}/bin/grep -q "\"$plugin@claude-plugins-official\": true" "$settings" 2>/dev/null; then
          dupes="$dupes  - $plugin@claude-plugins-official\n"
        fi
      done
      if [ -n "$dupes" ]; then
        echo ""
        echo "⚠ Claude: these plugins are now managed as hm skills and should be disabled:"
        printf "$dupes"
        echo "  Run: claude /plugin disable <name>"
        echo ""
      fi

      # Required plugins — auto-install missing/disabled ones via Claude's own
      # CLI (plugin state stays Claude-owned; hm never writes it directly).
      # Fail-soft: network/marketplace failures warn and leave a manual command.
      claudeBin="$HOME/.local/bin/claude"
      failed=""
      for plugin in ${lib.concatStringsSep " " requiredPlugins}; do
        if ! ${pkgs.gnugrep}/bin/grep -q "\"$plugin@claude-plugins-official\": true" "$settings" 2>/dev/null; then
          echo "Claude: installing plugin $plugin..."
          if ! [ -x "$claudeBin" ] \
            || ! "$claudeBin" plugin install "$plugin@claude-plugins-official" >/dev/null 2>&1; then
            failed="$failed  - $plugin@claude-plugins-official\n"
          fi
        fi
      done
      if [ -n "$failed" ]; then
        echo ""
        echo "⚠ Claude: failed to auto-install these required plugins:"
        printf "$failed"
        echo "  Run: claude plugin install <name>@claude-plugins-official"
        echo ""
      fi

      # Enabled plugins unknown to claude.nix — neither required nor hm-managed
      unknown=""
      for key in $(${pkgs.jq}/bin/jq -r '(.enabledPlugins // {}) | to_entries[] | select(.value == true) | .key' "$settings" 2>/dev/null); do
        plugin="''${key%%@*}"
        case " ${lib.concatStringsSep " " ( requiredPlugins ++ hmManagedPlugins )} " in
          *" $plugin "*) ;;
          *) unknown="$unknown  - $key\n" ;;
        esac
      done
      if [ -n "$unknown" ]; then
        echo ""
        echo "⚠ Claude: these enabled plugins are not tracked in claude.nix (add to requiredPlugins or disable):"
        printf "$unknown"
        echo ""
      fi
    fi
  '';

    # cc = claude code
    programs.zsh.shellAliases = {
        ccd = "claude --dangerously-skip-permissions";
        ccu = "claude-usage";
    };
}
