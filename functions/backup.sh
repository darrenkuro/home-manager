INSTALL_TAG=(MAC)
REQUIRED_TOOLS=()
_check_preamble || return 0

# ─────────────────────────────────────────────────────────────────────────────
# backup — run every backup at once, like `tidy` / `upgrade` for their halves.
# Run by hand, every 3 weeks: biome-archive copies what macOS drops after about 28
# days. Only logbook-backup also runs nightly.
#
#   backup            run each part in order, keep going after a failure
#   backup --dry-run  (or -n) pass --dry-run to every part
#
# The parts are a fixed, ordered list: a new *-backup function is added here by
# hand, never discovered (an alias or an unrelated function named *-backup must
# not run by accident). A part not defined on this machine (its INSTALL_TAG /
# INSTALL_PROFILE gate skipped it) is skipped, not failed. Returns 1 if any part
# failed. A real run reports the summary to the Hetzner status store
# (_status_put, stale after 24 days, before Biome loses any). UI helpers come
# from functions/_ui.sh.
# ─────────────────────────────────────────────────────────────────────────────
backup() {
    _help "$0" "$@" && return 0
    local dry_run=false args=() arg
    _flags "backup [--dry-run]" dry_run=--dry-run,-n -- "$@" || return
    $dry_run && args=(--dry-run)
    local parts=(anki-backup logbook-backup biome-archive)
    local part rc failed=0 summary=()
    for part in "${parts[@]}"; do
        _header "$part"
        if ! typeset -f "$part" > /dev/null; then
            _skip "$part (not installed on this machine)"
            summary+=("○ $part skipped")
            continue
        fi
        "$part" "${args[@]}"
        rc=$?
        if [ $rc -eq 0 ]; then
            summary+=("● $part ok")
        else
            summary+=("✗ $part failed (exit $rc)")
            failed=1
        fi
    done
    _header "Summary"
    local msg=""
    for arg in "${summary[@]}"; do
        printf '  %s\n' "$arg"
        msg="$msg, ${arg#* }"
    done
    if ! $dry_run; then
        local level=ok
        [ $failed -eq 0 ] || level=fail
        _status_put backup "$level" 2073600 "${msg#, }"
    fi
    return $failed
}
