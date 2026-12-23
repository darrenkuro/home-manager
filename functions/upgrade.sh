INSTALL_TAG=(MAC)
REQUIRED_TOOLS=(brew jq nix)
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# upgrade — the network half split out of `tidy`: brew update + upgrade,
# `claude update`, and every flake input (nixpkgs, …) through
# `scripts/bump-own.sh --upstream`, which commits and pushes flake.lock, the
# only file of the hm repo this touches. When the inputs changed it ends by
# running the `re` alias, so the new packages are live in the shell that
# follows; system-level parts (nix-darwin, casks) still wait for `sure`. The
# Alfred prefs repo is synced by `tsync`, not here.
#
#   upgrade            update + upgrade everything, then activate
#   upgrade --dry-run  (or -n) show what would be upgraded, change nothing
#
# Siblings: `tidy` (local disk reclaim — run it after to drop the old kegs an
# upgrade leaves behind) and `archive` (Finder-hides _archive/… folders).
# UI helpers come from functions/_ui.sh.
# ─────────────────────────────────────────────────────────────────────────────
upgrade() {
    _help "$0" "$@" && return 0
    local dry_run=false
    case "${1:-}" in
        "") ;;
        --dry-run | -n) dry_run=true ;;
        *)
            echo "usage: upgrade [--dry-run]" >&2
            return 2
            ;;
    esac

    # ─────────────────────────────────────────────────────────────────────────
    # 1. Homebrew — update formulae index, then upgrade outdated packages
    # ─────────────────────────────────────────────────────────────────────────
    _header "Updating Homebrew"

    _task "Updating formulae..."
    if $dry_run; then
        _skip "Updating formulae (dry run: index untouched)"
    else
        if brew update --quiet > /dev/null 2>&1; then _done "Formulae updated"; else _fail "brew update failed"; fi
    fi

    _task "Checking outdated packages..."
    # NO_AUTO_UPDATE: `brew outdated` otherwise implicitly refreshes the index —
    # we update explicitly above, and a dry run must stay read-only.
    local outdated
    outdated=$(HOMEBREW_NO_AUTO_UPDATE=1 brew outdated --quiet)
    if [[ -z "$outdated" ]]; then
        _skip "All packages up to date"
    elif $dry_run; then
        _done "Outdated packages:"
        echo "$outdated" | while read -r pkg; do _item "$pkg"; done
        _item "would run: brew upgrade"
    else
        if brew upgrade --quiet; then
            _done "Packages upgraded"
        else
            _fail "brew upgrade failed (some packages may be upgraded)"
        fi
        printf '  %bUpgraded:%b\n' "$_C_DIM" "$_C_RESET"
        echo "$outdated" | while read -r pkg; do _item "$pkg"; done
    fi

    # ─────────────────────────────────────────────────────────────────────────
    # 2. Claude Code — native install whose auto-updater hm disables
    #    (modules/apps/claude.nix), so this is the one place it gets updated.
    # ─────────────────────────────────────────────────────────────────────────
    _header "Claude Code"

    if ! command -v claude > /dev/null 2>&1; then
        _skip "claude not installed"
    elif $dry_run; then
        _item "installed: $(claude --version)"
        _item "would run: claude update"
    else
        claude update
    fi

    # ─────────────────────────────────────────────────────────────────────────
    # 3. Nix inputs — scripts/bump-own.sh --upstream: pull, `nix flake update`,
    #    build this machine's configuration with the new lock, then commit and
    #    push flake.lock (restored instead when the build fails).
    # ─────────────────────────────────────────────────────────────────────────
    _header "Nix flake inputs"

    local hm="${HM:-$HOME/.config/home-manager}"
    local lock="$hm/flake.lock"
    local activate=false
    if [[ ! -f "$lock" ]]; then
        _skip "flake.lock not found"
    elif $dry_run; then
        local age_days
        age_days=$((($(date +%s) - $(jq -r .nodes.nixpkgs.locked.lastModified "$lock")) / 86400))
        _item "nixpkgs is $age_days day(s) old"
        _item "would run: scripts/bump-own.sh --upstream, then \`re\` if the inputs changed"
    else
        local before
        before=$(< "$lock")
        # the private inputs are fetched over ssh: load keychain-stored keys, as `re` does
        ssh-add --apple-load-keychain -q 2> /dev/null
        if ! "$hm/scripts/bump-own.sh" --upstream; then
            _fail "Inputs not updated (flake.lock unchanged)"
        elif [[ "$(< "$lock")" == "$before" ]]; then
            _skip "Inputs already up to date"
        else
            _done "Inputs updated and built"
            activate=true
        fi
    fi

    # shellcheck disable=SC2016  # the backticks are display text
    printf '\n%b✓%b %bUpgrade complete%b %b— run `tidy` to reclaim old kegs%b\n\n' \
        "$_C_GREEN" "$_C_RESET" "$_C_BOLD" "$_C_RESET" "$_C_DIM" "$_C_RESET"

    # ─────────────────────────────────────────────────────────────────────────
    # 4. Activate — the `re` alias itself (modules/system/aliases.nix), never a
    #    copy of its command: the flake target stays the one the last rebuild
    #    baked in. Last step: `re` ends by replacing this shell.
    # ─────────────────────────────────────────────────────────────────────────
    if $activate; then
        _header "Activating (re)"
        if [[ -n "${aliases[re]:-}" ]]; then
            eval "${aliases[re]}"
        else
            _warn "no \`re\` alias in this shell: run it yourself to activate"
        fi
    fi
}
