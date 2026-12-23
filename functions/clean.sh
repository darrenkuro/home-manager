INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=()
_check_preamble || return 0

# `clean` was merged into `tidy` (functions/tidy.sh), which now does everything
# clean used to plus cache/Xcode/pnpm/Nix reclaim. This thin front-end keeps the
# `clean` muscle-memory working. On the ft box (Linux — `tidy` is MAC-only) it
# falls back to a minimal, dependency-free $HOME scrub.
clean() {
    _help "$0" "$@" && return 0
    if command -v tidy > /dev/null 2>&1; then
        tidy "$@"
        return
    fi
    if [ "${HM_NAME:-}" != FT ]; then
        echo "clean: tidy is unavailable here and the minimal scrub is ft-only" >&2
        return 1
    fi
    # ── ft fallback: lightweight $HOME scrub (no brew/nix/xcode) ──
    # Uses /bin/rm because `rm` is aliased to `trash`.
    /bin/rm -rf "$HOME/.cache" "$HOME/.npm" "$HOME/.matplotlib" \
        "$HOME/.aspnet" "$HOME/.dotnet" "$HOME/.nuget" "$HOME/.templateengine" \
        "$HOME/.docker" "$HOME/.lesshst" "$HOME"/.zcompdump*(N)
    /bin/rm -f "$HOME/.DS_Store"
    echo "clean: done (minimal scrub)"
}
