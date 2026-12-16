#!/bin/bash
# Bump flake inputs and keep flake.lock in step with origin, so the two Macs
# never race on lock commits.
#
#   bump-own.sh             my own inputs (claude-config, bocal, drill) to their
#                           pushed HEAD. Run by the `re` / `sure` aliases
#                           (modules/system/aliases.nix) right before the rebuild
#   bump-own.sh --upstream  every input, upstream ones too (nixpkgs, nix-darwin,
#                           home-manager, …). Run by `upgrade`
#
#   1. pull --rebase --autostash   a lock-only conflict (both Macs bumped) is
#                                  resolved by taking origin's lock; step 2
#                                  re-bumps on top of it
#   2. nix flake update [<own inputs>]
#   3. --upstream only: build this machine's home configuration with the new
#      lock. No rebuild follows to catch a nixpkgs that does not build, and a
#      pushed lock reaches the other Mac: on failure the lock is restored
#   4. commit flake.lock if it changed (pathspec: only the lock)
#   5. push                        the other Mac's next `re` starts from here
#
# Fail-soft without --upstream: offline, no ssh key or a conflict beyond
# flake.lock warn and the build goes on with the local lock. With --upstream a
# failed update or build exits 1 and leaves flake.lock as it was. Ctrl-C during
# the bump exits 130, which aborts the alias chain (nix itself exits 1 on
# SIGINT, same as offline).
set -u

HM="${HM:-$HOME/.config/home-manager}"
INPUTS=(claude-config bocal drill)
MSG="flake: bump ${INPUTS[0]}, ${INPUTS[1]}, ${INPUTS[2]}"
upstream=false

warn() { printf '\033[1;33m⚠ %s\033[0m\n' "$1" >&2; }
g() { git -C "$HM" "$@"; }
rebasing() { [ -d "$HM/.git/rebase-merge" ] || [ -d "$HM/.git/rebase-apply" ]; }

case "${1:-}" in
    "") ;;
    --upstream)
        upstream=true
        MSG="flake: update all inputs"
        # flake attributes are the lowercase machine names (HM_NAME: modules/system/env.nix)
        machine=$(printf '%s' "${HM_NAME:-}" | tr '[:upper:]' '[:lower:]')
        [ -n "$machine" ] || {
            warn "HM_NAME is not set — cannot tell which configuration to build"
            exit 1
        }
        ;;
    *)
        echo "usage: bump-own.sh [--upstream]" >&2
        exit 2
        ;;
esac

# During a rebase, "ours" is the side being rebased onto — origin. A commit that
# becomes empty once the lock is taken from origin is skipped, never --continue'd
# (a failing --continue can also mean the *next* commit conflicted, so it is never
# chained with --skip).
resolve_lock_conflicts() {
    local n=0
    while rebasing && [ $((n += 1)) -le 20 ]; do
        [ "$(g diff --name-only --diff-filter=U)" = "flake.lock" ] || return 1
        g checkout -q --ours -- flake.lock && g add flake.lock
        if g diff --cached --quiet; then
            g rebase --skip > /dev/null 2>&1 || return 1
        else
            GIT_EDITOR=true g rebase --continue > /dev/null 2>&1 || true
        fi
    done
    ! rebasing
}

# On a side branch, a pull --rebase onto origin/main would rewrite it and the
# lock bump would land there: build the branch as it is.
if [ "$(g symbolic-ref --short -q HEAD)" != main ]; then
    warn "not on main — skipping the pull and the own-input bump"
    exit 0
fi

# 1. sync with origin
if ! g pull -q --rebase --autostash origin main 2> /dev/null; then
    if rebasing; then
        if ! resolve_lock_conflicts; then
            g rebase --abort
            warn "hm pull: conflict beyond flake.lock — building the local lock; fix by hand: git -C \$HM pull --rebase"
        fi
    else
        warn "hm pull failed (offline?) — building the local lock"
    fi
fi

# 2. bump the inputs
(
    trap 'exit 130' INT
    if $upstream; then
        nix flake update --flake "$HM"
    else
        nix flake update "${INPUTS[@]}" --flake "$HM"
    fi
)
status=$?
[ "$status" -eq 130 ] && exit 130
if [ "$status" -ne 0 ]; then
    $upstream && {
        warn "flake update failed — flake.lock left as it was"
        exit 1
    }
    warn "own-input bump failed — building the current lock"
fi

# 3. --upstream: the new lock must build here before it is committed and pushed
if $upstream && ! g diff --quiet -- flake.lock; then
    if ! nix build "$HM#homeConfigurations.$machine.activationPackage" --no-link; then
        g checkout -q -- flake.lock
        warn "the updated inputs do not build — flake.lock restored, nothing committed"
        exit 1
    fi
fi

# 4. commit the lock on its own
g diff --quiet -- flake.lock || g commit -q -m "$MSG" -- flake.lock

# 5. push whatever is ahead of origin (the lock commit rides on top of main)
if [ -n "$(g log --oneline '@{upstream}..' 2> /dev/null)" ]; then
    g push -q origin main 2> /dev/null || warn "hm push failed — push later: git -C \$HM push"
fi
exit 0
