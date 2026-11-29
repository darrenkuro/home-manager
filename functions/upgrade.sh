INSTALL_TAG=(MAC)
REQUIRED_TOOLS=(brew jq)
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# upgrade — the network half split out of `tidy`: brew update + upgrade,
# `claude update`, plus a report-only Nix inputs reminder. Never mutates the hm repo (nix flake
# update changes flake.lock, which needs a commit — that stays manual). The
# Alfred prefs repo is synced by `tsync`, not here.
#
#   upgrade            update + upgrade everything
#   upgrade --dry-run  (or -n) show what would be upgraded, change nothing
#
# Siblings: `tidy` (local disk reclaim — run it after to drop the old kegs an
# upgrade leaves behind) and `archive` (Finder-hides _archive/… folders).
# UI helpers come from functions/_ui.sh.
# ─────────────────────────────────────────────────────────────────────────────
upgrade() {
    local dry_run=false
    case "${1:-}" in
        "") ;;
        --dry-run | -n) dry_run=true ;;
        *) echo "usage: upgrade [--dry-run]" >&2; return 2 ;;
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
    # 3. Nix inputs — report-only. `nix flake update` rewrites flake.lock in
    #    the hm repo and needs a commit before `re`, so it stays a manual step;
    #    this just surfaces how stale the inputs are.
    # ─────────────────────────────────────────────────────────────────────────
    _header "Nix flake inputs"

    local lock="${HM:-$HOME/.config/home-manager}/flake.lock"
    if [[ -f "$lock" ]]; then
        local age_days
        age_days=$((($(date +%s) - $(jq -r .nodes.nixpkgs.locked.lastModified "$lock")) / 86400))
        printf '  %bℹ%b nixpkgs is %b%d day(s) old%b — refresh with: %bnix flake update && re%b\n' \
            "$_C_CYAN" "$_C_RESET" "$_C_BOLD" "$age_days" "$_C_RESET" "$_C_BOLD" "$_C_RESET"
    else
        _skip "flake.lock not found"
    fi

    printf '\n%b✓%b %bUpgrade complete%b %b— run `tidy` to reclaim old kegs%b\n\n' \
        "$_C_GREEN" "$_C_RESET" "$_C_BOLD" "$_C_RESET" "$_C_DIM" "$_C_RESET"
}
