INSTALL_TAG=(MAC)
REQUIRED_TOOLS=(brew)
_check_preamble || return 0

# Helpers for `tidy`, top level so a run leaves nothing behind. Through zsh's
# dynamic scope they read and update these locals of `tidy`: dry_run,
# section_free, removed, open_paths, total_freed.

# container free space (bytes) for the end-of-run reclaim report
_tidy_free_bytes() { diskutil info / 2> /dev/null | awk -F'[()]' '/Container Free Space/{gsub(/[^0-9]/,"",$2); print $2}'; }

_tidy_human() { # bytes → "1.2 GB" / "285 MB"
    if (($1 >= 1000000000)); then awk -v b="$1" 'BEGIN{printf "%.1f GB", b/1e9}'
    else awk -v b="$1" 'BEGIN{printf "%d MB", b/1e6}'; fi
}
_tidy_section_end() {
    [[ -n "$section_free" ]] || return 0
    local delta=$(($(_tidy_free_bytes) - section_free))
    if ((delta > 0)); then
        printf '  %b↳ %s reclaimed%b\n' "$_C_DIM" "$(_tidy_human "$delta")" "$_C_RESET"
    else
        printf '  %b↳ nothing reclaimed%b\n' "$_C_DIM" "$_C_RESET"
    fi
    section_free=""
}
_tidy_section() { # _header that measures: closes the previous section, snapshots this one
    _tidy_section_end
    _header "$1"
    $dry_run || section_free=$(_tidy_free_bytes)
}

# Remove one regenerable $HOME entry (file or dir). Refuses nix-store symlinks.
_tidy_safe_rm() {
    local p="$1"
    [[ -e "$p" || -L "$p" ]] || return 0
    if [[ -L "$p" ]] && readlink "$p" | grep -q '/nix/store'; then
        _item "skip $(_tildify "$p") (home-manager symlink)"
        return 0
    fi
    if $dry_run; then
        _item "would remove $(_tildify "$p")"
    else
        /bin/rm -rf "$p" 2> /dev/null && _item "removed $(_tildify "$p")"
    fi
    removed=$((removed + 1))
}

# true if $1, or anything beneath it, is open (the trailing "/" on both
# sides makes one fixed-string match cover "is the file" and "is inside")
_tidy_in_use() { grep -qF -- "$1/" <<< "$open_paths"; }

# Clear the CONTENTS of a cache dir (keep the dir), with size accounting.
# A top-level entry with anything open beneath it is kept whole.
_tidy_clear_contents() {
    local dir="${1:A}" # resolved: lsof reports real paths
    [[ -d "$dir" ]] || return 0
    _task "$(_tildify "$dir")"
    if [[ -z "$open_paths" ]]; then
        _fail "$(_tildify "$dir") not cleared (lsof listed no open files, so in-use entries are unknown)"
        return 0
    fi
    local entry kb=0 kept=0 note=""
    local -a doomed
    # (ND): include dotfiles, and expand to nothing on an empty dir instead of
    # aborting with zsh's "no matches found" (a glob error, not an rm error)
    for entry in "${dir:?}"/*(ND); do
        if _tidy_in_use "$entry"; then kept=$((kept + 1)); else doomed+=("$entry"); fi
    done
    ((${#doomed})) && kb=$(du -skc "${doomed[@]}" 2> /dev/null | tail -1 | cut -f1)
    total_freed=$((total_freed + kb))
    ((kept)) && note=", kept $kept in use"
    if $dry_run; then
        _item "would free ~$((kb / 1024))MB$note"
    else
        ((${#doomed})) && /bin/rm -rf "${doomed[@]}" 2> /dev/null
        _done "$(_tildify "$dir") (${_C_DIM}~$((kb / 1024))MB$note${_C_RESET})"
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# tidy — local disk reclaim + $HOME audit. No network: reclaims disk from
# regenerable caches, scrubs dead dotfile scatter from $HOME, prunes package
# stores (pnpm/brew), garbage-collects Nix, then audits $HOME.
#
# Siblings: `upgrade` (brew update/upgrade — the network half, split out so a
# quick reclaim never costs a full upgrade cycle) and `archive` (Finder-hides
# _archive/_processing/_trash folders). UI helpers come from functions/_ui.sh.
#
#   tidy             run everything
#   tidy --dry-run   (or -n) preview every action + size, delete NOTHING
#   tidy --ds-store  also sweep .DS_Store files recursively under local
#                    ~/Documents and ~/Desktop (opt-in; combines with -n)
#
# Safety invariants:
#   • Deletes with /bin/rm, never `rm` (which is aliased to `trash`) — so cache
#     clears actually free space instead of silently refilling the Trash.
#   • $HOME scrubbing is whitelist-only (see _tidy_safe_rm): it refuses any symlink
#     into /nix/store (home-manager-managed dotfiles) and only removes an explicit
#     allow-list of regenerable junk. Credential/state dirs (.ssh .gnupg .aws
#     .config .local …) are never candidates.
#   • Cache clears remove directory *contents*, keeping the dir itself — apps
#     expect it to exist and regenerate only what they need.
#   • Cache entries a running process holds open are kept (see _tidy_in_use):
#     a cache is only safe to delete while its owner is not using it.
# ─────────────────────────────────────────────────────────────────────────────
tidy() {
    _help "$0" "$@" && return 0
    local dry_run=false ds_store=false arg
    for arg in "$@"; do
        case "$arg" in
            --dry-run | -n) dry_run=true ;;
            --ds-store) ds_store=true ;;
            *) echo "usage: tidy [--dry-run] [--ds-store]" >&2; return 2 ;;
        esac
    done

    local total_freed=0 # kB, pre-delete du sum — only reported in dry-run; live runs print per-section host deltas

    # ── Home-audit config (edit as your setup evolves) ────────────────────────
    # Approved top-level $HOME entries. Anything present but NOT listed here is
    # flagged by the "Auditing $HOME" section so new scatter can't hide. Grouped
    # by *why* it's allowed — move borderline entries in once you've decided to
    # keep them; leave them out to keep getting reminded every run.
    local home_approved=(
        # nix / home-manager managed dotfiles + infra
        .bash_profile .bashrc .profile .zshenv .nix-defexpr .nix-profile
        .clang-format # global fallback style — clang-format only does ancestor search; -style=file:<path> would kill per-project configs
        .terminfo # Ghostty terminfo compiled by home.nix so SSH sessions get xterm-ghostty
        # XDG base dirs
        .cache .config .local
        # macOS standard home
        Applications Desktop Documents Downloads Library Movies Music Pictures Public .Trash
        # hardcoded-path tools (can't be XDG'd — deleting forces re-link/re-setup)
        .ssh .dropbox Dropbox .yarn
        # data we intentionally keep in-place
        .claude .vscode .vscode-shared
        # SwiftPM compat symlinks (0B) → real data lives in ~/Library; auto-regenerated
        .swiftpm
    )

    # Legacy path → the env var that is supposed to relocate it out of $HOME.
    # If the legacy path still exists AND the var is set, that's XDG *drift*:
    # a stale copy the var failed to prevent. Reported (never auto-deleted) so
    # you can confirm each relocation is actually taking effect.
    # Keep this in sync with the relocation vars in lib/xdg-paths.nix and
    # modules/system/env.nix — every var that moves a ~/.dotfile out of $HOME
    # should appear here so the audit can confirm the relocation is winning.
    local -A xdg_relocated=(
        # tool homes / data dirs (lib/xdg-paths.nix)
        .wakatime          WAKATIME_HOME
        .cargo             CARGO_HOME
        .rustup            RUSTUP_HOME
        .bundle            BUNDLE_USER_HOME
        .gem               GEM_SPEC_CACHE # spec-index cache is what reappears here, not installs (GEM_HOME)
        .rbenv             RBENV_ROOT
        .android           ANDROID_USER_HOME
        .docker            DOCKER_CONFIG
        .npm               npm_config_cache
        .npmrc             NPM_CONFIG_USERCONFIG
        .copilot           COPILOT_HOME
        .cups              LPDEST # not a relocation — LPDEST obviates the lpoptions default-printer line; reappearance means real per-printer options were written
        .nuget             NUGET_PACKAGES
        .matplotlib        MPLCONFIGDIR
        .pkuseg            PKUSEG_HOME
        .clasprc.json      clasp_config_auth
        .homebrew          XDG_CONFIG_HOME # brew tap-trust store; env-scrubbed brew (sudo) falls back here — see darwin.nix extraEnv
        # shell / REPL history files (modules/system/env.nix)
        .bash_history      HISTFILE
        .zsh_sessions      SHELL_SESSIONS_DISABLE # not a relocation: Terminal.app sessions are switched off outright
        .python_history    PYTHON_HISTORY
        .node_repl_history NODE_REPL_HISTORY
        .psql_history      PSQL_HISTORY
    )

    local free_before
    free_before=$(_tidy_free_bytes)

    # Per-section reclaim. Host free space is the one ground-truth measure:
    # du-before-delete overstates partial removals, brew/pnpm/simctl report
    # nothing, and docker/fstrim measure inside the Colima VM, not the host
    # disk. So snapshot free bytes at every section boundary and print the
    # delta (noise from concurrent writes is possible, but it always sums to
    # the final ♻ line). Dry runs delete nothing, so they print no deltas.
    local section_free=""

    # Every path one of my processes holds open (files, cwds, mmaps), one per
    # line with a trailing "/", snapshotted once. rm on an open
    # file removes only its name: the owner keeps a handle to a nameless file,
    # and macOS SQLite then fails every write (SQLITE_IOERR_VNODE) until the
    # process restarts. Clearing ~/Library/Caches under a running cloudd stalled
    # all iCloud sync that way for two days (2026-11-28).
    # -nPl: no DNS/port/user lookups (0.2s instead of 5s).
    local open_paths
    open_paths=$(lsof -nPl -u "$UID" -Fn 2> /dev/null | sed -n 's|^n\(/.*\)|\1/|p')

    # ─────────────────────────────────────────────────────────────────────────
    # 1. Scrub $HOME — dead dotfile scatter (absorbed from the old `clean`)
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section "Scrubbing \$HOME"

    # Regenerable caches/artifacts that keep reappearing in $HOME despite XDG.
    # NOTE: relocated paths (.npm .docker .nuget .matplotlib …) are deliberately
    # NOT here — they're report-only via the xdg_relocated drift map, so a broken
    # relocation surfaces as a warning instead of a silent delete. Only genuinely
    # ownerless, non-relocated junk that has no env var belongs in this list.
    local home_junk=(
        "$HOME/.node-gyp" "$HOME/.aspnet" "$HOME/.dotnet"
        "$HOME/.templateengine" "$HOME/.lesshst"
        "$HOME/.DS_Store" "$HOME/.claude.json.backup"
    )
    local removed=0 p name
    for p in "${home_junk[@]}"; do _tidy_safe_rm "$p"; done
    # host/version-suffixed zsh compdumps ((N) = expand to nothing if absent)
    for p in "$HOME"/.zcompdump*(N); do _tidy_safe_rm "$p"; done

    # Empty dead dirs from tools you don't use — removed ONLY while still empty,
    # so if you ever start using one, its data is automatically spared.
    for name in .ansible .bun .yarn .pdf-filler-profiles .pdf-toolkit-files; do
        p="$HOME/$name"
        [[ -d "$p" && -z "$(ls -A "$p" 2> /dev/null)" ]] && _tidy_safe_rm "$p"
    done
    [[ $removed -eq 0 ]] && printf '  %bnothing to scrub%b\n' "$_C_DIM" "$_C_RESET"

    # Opt-in (--ds-store): recursive .DS_Store sweep over LOCAL trees only.
    # Dropbox is deliberately excluded: nothing is ever rm'd inside
    # ~/Library/CloudStorage (deletion there = move to Dropbox/_trash), the
    # FileProvider walk hangs on online-only dirs, and Dropbox never syncs
    # .DS_Store anyway (on its ignored-files list), so they cost nothing there.
    # `command find`: plain find, no -L, so symlinks into Dropbox aren't followed.
    if $ds_store; then
        local ds_roots=("$HOME/Documents" "$HOME/Desktop") ds_count
        ds_count=$(command find "${ds_roots[@]}" -xdev -type f -name .DS_Store 2> /dev/null | wc -l | tr -d ' ')
        if ((ds_count == 0)); then
            printf '  %bno .DS_Store files under ~/Documents ~/Desktop%b\n' "$_C_DIM" "$_C_RESET"
        elif $dry_run; then
            _item "would remove $ds_count .DS_Store files under ~/Documents ~/Desktop"
        else
            command find "${ds_roots[@]}" -xdev -type f -name .DS_Store -delete 2> /dev/null
            _item "removed $ds_count .DS_Store files under ~/Documents ~/Desktop"
        fi
    fi

    # ─────────────────────────────────────────────────────────────────────────
    # 2. Clear caches (contents only; every entry regenerates on demand)
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section "Clearing caches"

    local dir
    local cache_dirs=(
        "$HOME/Library/Caches"                              # app caches: Spotify, Brave, Homebrew…
        "$HOME/.cache"                                      # XDG caches: npm, pnpm, nix, typescript
        "$HOME/Library/Application Support/Caches"          # shared app cache bucket
        "$HOME/Library/Application Support/Code/CachedData" # VS Code compiled-code cache
        "$HOME/Library/Application Support/Claude/Cache"      # Claude desktop (Electron) HTTP cache
        "$HOME/Library/Application Support/Claude/Code Cache" # Claude desktop V8 compiled-JS cache
    )
    for dir in "${cache_dirs[@]}"; do _tidy_clear_contents "$dir"; done

    # ─────────────────────────────────────────────────────────────────────────
    # 3. Xcode / iOS simulator caches — the big reclaimers
    #    DeviceSupport = per-iOS-VERSION debug symbols. Deleting them costs a
    #    ONE-TIME ~1–3 min re-extract the next time you connect a device running
    #    a given iOS version — NOT every plug-in, and only for versions you
    #    actually connect again. DerivedData rebuilds. Archives are left alone.
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section "Clearing Xcode caches"

    local xcode_dirs=(
        "$HOME/Library/Developer/Xcode/DerivedData"
        "$HOME/Library/Developer/Xcode/iOS DeviceSupport"
        "$HOME/Library/Developer/Xcode/watchOS DeviceSupport"
        "$HOME/Library/Developer/Xcode/tvOS DeviceSupport"
    )
    for dir in "${xcode_dirs[@]}"; do _tidy_clear_contents "$dir"; done

    # Delete only simulators whose runtime is no longer installed (orphans);
    # your active/usable simulators are kept. simctl ships with Xcode itself:
    # a Mac with only the Command Line Tools has xcrun but no simctl.
    if ! xcrun --find simctl > /dev/null 2>&1; then
        _skip "no Xcode on this Mac (simulator cleanup skipped)"
    else
        _task "Removing unavailable simulators"
        if $dry_run; then
            _item "would run: xcrun simctl delete unavailable"
        else
            if xcrun simctl delete unavailable > /dev/null 2>&1; then _done "Unavailable simulators removed"; else _fail "simctl delete unavailable failed"; fi
        fi

        # Per-macOS-build pre-linked simulator libraries (root-owned, but simctl
        # removes them without sudo). Rebuilt in a few minutes on next sim boot.
        local dyld_dir="/Library/Developer/CoreSimulator/Caches/dyld" kb
        if [[ -d "$dyld_dir" ]]; then
            kb=$(du -sk "$dyld_dir" 2> /dev/null | cut -f1)
            total_freed=$((total_freed + kb))
            _task "Simulator dyld shared caches"
            if $dry_run; then
                _item "would free ~$((kb / 1024))MB"
            else
                if xcrun simctl runtime dyld_shared_cache remove --all > /dev/null 2>&1; then
                    _done "Simulator dyld caches (${_C_DIM}~$((kb / 1024))MB${_C_RESET})"
                else
                    _fail "Simulator dyld cache removal failed"
                fi
            fi
        fi
    fi

    $dry_run && printf '  %bWould free: ~%dMB (caches + Xcode)%b\n' "$_C_DIM" "$((total_freed / 1024))" "$_C_RESET"

    # ─────────────────────────────────────────────────────────────────────────
    # 4. Prune package stores (safe: only unreferenced/outdated content removed;
    #    updating/upgrading packages lives in `upgrade`, not here)
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section "Pruning package stores"

    if command -v pnpm > /dev/null 2>&1; then
        _task "pnpm store prune"
        if $dry_run; then
            _item "would run: pnpm store prune"
        else
            if pnpm store prune > /dev/null 2>&1; then _done "pnpm store pruned"; else _fail "pnpm store prune failed"; fi
        fi
    else
        _skip "pnpm not installed"
    fi

    # Claude Code (native install) keeps every version it ever downloaded,
    # ~200-400MB each; keep only the one ~/.local/bin/claude points at.
    # versions/<ver> is a symlink into bundles/<ver>@<hash>/ (the app bundle):
    # sweep non-dir entries and bundles, keeping the bundle the live one is in.
    local claude_live claude_dir old_bin
    claude_live=$(readlink "$HOME/.local/bin/claude" 2> /dev/null)
    claude_dir="$HOME/.local/share/claude/versions"
    if [[ -f "$claude_live" ]]; then
        for old_bin in "$claude_dir"/*(N^/) "$claude_dir"/bundles/*(N/); do
            [[ "$old_bin" == "$claude_live" || "${claude_live:A}" == "${old_bin:A}"/* ]] && continue
            if $dry_run; then
                _item "would remove Claude Code ${old_bin:t}"
            else
                /bin/rm -rf "$old_bin" && _item "removed Claude Code ${old_bin:t}"
            fi
        done
    fi

    _task "brew cleanup"
    if $dry_run; then
        _item "would run: brew cleanup && brew autoremove"
    else
        if brew cleanup --quiet > /dev/null 2>&1; then _done "brew cleanup complete"; else _fail "brew cleanup failed"; fi
        _task "brew autoremove"
        if brew autoremove --quiet > /dev/null 2>&1; then _done "brew autoremove complete"; else _fail "brew autoremove failed"; fi
    fi

    # Docker (Colima) — images and build cache are never expired by Docker
    # itself, so prune anything no container references that is >14d old.
    # Volumes are deliberately NOT pruned (they hold data). Only acts when the
    # VM is already up: tidy must not boot a VM. The prune frees space inside
    # the VM; fstrim (passwordless sudo *inside* the VM, not on the host) hands
    # the freed blocks back to macOS so the sparse disk image actually shrinks.
    # Each profile is its own VM: default (`colima` context) and grader (`colima-grader`, the student-code sandbox).
    if ! command -v colima > /dev/null 2>&1; then
        _skip "colima not installed"
    else
        local profile ctx
        for profile in default grader; do
            ctx=colima; [[ $profile != default ]] && ctx="colima-$profile"
            if ! colima status -p "$profile" > /dev/null 2>&1; then
                _skip "colima $profile not running (docker prune skipped)"
                continue
            fi
            _task "docker system prune on $profile (unused images >14d, build cache)"
            if $dry_run; then
                _item "would run: docker --context $ctx system prune -af --filter until=336h"
                _item "reclaimable now: $(docker --context "$ctx" system df --format '{{.Reclaimable}}' 2> /dev/null | head -1)"
                _item "would run: colima ssh -p $profile -- sudo fstrim -a"
            else
                local pruned trimmed
                pruned=$(docker --context "$ctx" system prune -af --filter until=336h 2> /dev/null | grep -i 'reclaimed' | tail -1)
                _done "docker pruned on $profile (${_C_DIM}${pruned:-nothing to reclaim}${_C_RESET})"
                _task "fstrim colima $profile disk"
                # sync first: blocks freed moments ago aren't trimmable until ext4 commits
                trimmed=$(colima ssh -p "$profile" -- sh -c 'sync; sudo fstrim -av' 2> /dev/null | grep 'lima-colima' | sed -E 's/.*: ([^(]+) .*/\1/')
                _done "colima $profile disk trimmed (${_C_DIM}${trimmed:-0 B}${_C_RESET})"
            fi
        done
    fi

    # ─────────────────────────────────────────────────────────────────────────
    # 5. Nix garbage collection — drop generations older than 7 days.
    #    User + home-manager profiles only (no sudo); these are what `re` creates.
    #    The root-owned nix-darwin system profile (what `sure` creates) is skipped
    #    silently here — it's pruned weekly by nix.gc in darwin.nix, or by hand
    #    with `sudo nix-collect-garbage --delete-older-than 14d`.
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section "Nix garbage collection"

    if ! command -v nix-collect-garbage > /dev/null 2>&1; then
        _skip "nix not installed"
    elif $dry_run; then
        _task "Scanning generations (dry run)..."
        local ngc_preview
        ngc_preview=$(nix-collect-garbage --delete-older-than 7d --dry-run 2>&1 | grep -iE "would|delete" | tail -1)
        _done "Nix GC"
        _item "${ngc_preview:-would delete generations older than 7d}"
    else
        _task "Deleting generations older than 7d..."
        local ngc_freed
        ngc_freed=$(nix-collect-garbage --delete-older-than 7d 2>&1 | grep -iE "freed" | tail -1)
        _done "Nix GC (${_C_DIM}${ngc_freed:-done}${_C_RESET})"
    fi

    # ─────────────────────────────────────────────────────────────────────────
    # 6. Audit $HOME — report-only. Two checks:
    #    (a) XDG drift  — a relocated tool left a legacy copy behind ($var set
    #        but the old ~/.foo still exists → the relocation isn't winning).
    #    (b) Unlisted   — a top-level entry absent from home_approved above.
    #    Nothing is deleted here; this is the "is my $HOME still correct?" report.
    # ─────────────────────────────────────────────────────────────────────────
    _tidy_section_end
    _header "Auditing \$HOME"

    # (a) XDG drift — legacy path present despite its relocation var being set.
    local drift=0 var val
    for name in "${(@k)xdg_relocated}"; do # @k: each key stays a separate word
        var="${xdg_relocated[$name]}"
        val="${(P)var}" # indirect: value of the env var *named* $var
        if [[ -e "$HOME/$name" && -n "$val" ]]; then
            printf '  %b⚠%b %s exists but %b$%s%b→%s %b(stale copy — safe to remove)%b\n' \
                "$_C_YELLOW" "$_C_RESET" "$name" "$_C_BOLD" "$var" "$_C_RESET" "$(_tildify "$val")" "$_C_DIM" "$_C_RESET"
            drift=$((drift + 1))
        fi
    done
    [[ $drift -eq 0 ]] && printf '  %b✓ no XDG drift — every relocated tool stays out of $HOME%b\n' "$_C_DIM" "$_C_RESET"

    # (b) Unlisted entries — present in $HOME but not on the approved list.
    #     (drift entries already reported above are skipped to avoid double-listing)
    local -A approved_set
    for name in "${home_approved[@]}"; do approved_set[$name]=1; done
    local unlisted=0 e
    for e in "$HOME"/.*(N) "$HOME"/*(N); do
        name="${e:t}" # zsh basename
        [[ "$name" == "." || "$name" == ".." ]] && continue
        [[ -n "${approved_set[$name]}" || -n "${xdg_relocated[$name]}" ]] && continue
        printf '  %b?%b %s %b(unlisted — review, then approve or clean)%b\n' \
            "$_C_CYAN" "$_C_RESET" "$name" "$_C_DIM" "$_C_RESET"
        unlisted=$((unlisted + 1))
    done
    [[ $unlisted -eq 0 ]] && printf '  %b✓ every top-level entry is on the approved list%b\n' "$_C_DIM" "$_C_RESET"

    # ─────────────────────────────────────────────────────────────────────────
    if ! $dry_run; then
        local free_after delta
        free_after=$(_tidy_free_bytes)
        delta=$((free_after - free_before))
        printf '  %b♻%b Reclaimed %s GB — now %s GB free\n' "$_C_GREEN" "$_C_RESET" \
            "$(awk -v d="$delta" 'BEGIN{printf "%.1f", d/1e9}')" \
            "$(awk -v f="$free_after" 'BEGIN{printf "%.1f", f/1e9}')"
    fi
    printf '\n%b✓%b %bTidy complete%b\n\n' "$_C_GREEN" "$_C_RESET" "$_C_BOLD" "$_C_RESET"
}
