#!/bin/bash
# BTM (Login Items) fix-ups that nix-darwin can't express, run by `sure` after
# the system switch: patch the Nix daemon plists with AssociatedBundleIdentifiers,
# codesign the app stubs, unregister stray /nix/store stub copies from
# LaunchServices, and regroup third-party helper agents under their vendor app.
#
# This script is idempotent - it checks if plists are already patched and only
# makes changes if needed.

set -euo pipefail

# Get real user info (not root when running via sudo)
real_user="${SUDO_USER:-$(whoami)}"
real_home=$(eval echo "~$real_user")

BUNDLE_ID="com.local.nix.stub"
STUBS_DIR="$real_home/.local/share/app-stubs"
NIX_APP="$STUBS_DIR/Nix.app"
CODESIGN_ID="Apple Development: odon5ht@gmail.com (497TM5HK44)"
ACTIVATE_PLIST="/Library/LaunchDaemons/org.nixos.activate-system.plist"

# Plists that need AssociatedBundleIdentifiers
PLISTS=(
    "/Library/LaunchDaemons/org.nixos.nix-daemon.plist"
    "/Library/LaunchDaemons/org.nixos.darwin-store.plist"
    "/Library/LaunchDaemons/org.nixos.nix-gc.plist"
    "/Library/LaunchDaemons/org.nixos.nix-optimise.plist"
)

# Failures are reported loudly but don't stop the remaining plists/stubs;
# the script exits non-zero at the end if anything failed.
failures=0

echo "BTM: checking Nix daemon plists..."

# Helper: Check if plist has our bundle ID
is_patched() {
    local plist=$1
    /usr/libexec/PlistBuddy -c "Print :AssociatedBundleIdentifiers:0" "$plist" 2> /dev/null | grep -q "$BUNDLE_ID"
}

# Helper: Check if ProgramArguments points to our wrapper
uses_wrapper() {
    local plist=$1
    /usr/libexec/PlistBuddy -c "Print :ProgramArguments:0" "$plist" 2> /dev/null | grep -q "$NIX_APP"
}

# Patch AssociatedBundleIdentifiers for standard plists
for plist in "${PLISTS[@]}" "$ACTIVATE_PLIST"; do
    if [[ -f "$plist" ]]; then
        if is_patched "$plist"; then
            echo "  already patched: $(basename "$plist")"
        elif /usr/libexec/PlistBuddy \
            -c "Add :AssociatedBundleIdentifiers array" \
            -c "Add :AssociatedBundleIdentifiers:0 string $BUNDLE_ID" \
            "$plist"; then
            echo "  patched AssociatedBundleIdentifiers: $(basename "$plist")"
        else
            echo "  error: failed to patch $(basename "$plist")" >&2
            failures=$((failures + 1))
        fi
    fi
done

# Special handling for activate-system: create wrapper if needed
if [[ -f "$ACTIVATE_PLIST" ]] && ! uses_wrapper "$ACTIVATE_PLIST"; then
    echo "  patching activate-system wrapper..."

    # Extract the activate-system-start path from the plist
    # Could be in ProgramArguments:0 (direct) or ProgramArguments:2 (via /bin/sh)
    activate_path=""
    for idx in 0 1 2; do
        cmd=$(/usr/libexec/PlistBuddy -c "Print :ProgramArguments:$idx" "$ACTIVATE_PLIST" 2> /dev/null || true)
        if [[ "$cmd" == *"activate-system"* ]]; then
            # Extract store path, handling both direct paths and shell commands
            activate_path=$(echo "$cmd" | grep -o '/nix/store/[^[:space:]"]*activate-system[^[:space:]"]*' | head -1)
            break
        fi
    done

    if [[ -z "$activate_path" ]]; then
        echo "  error: could not find activate-system path in plist" >&2
        failures=$((failures + 1))
    else
        wrapper="$NIX_APP/Contents/MacOS/NixActivateSystem"

        # Create wrapper script
        cat > "$wrapper" << 'WRAPPER_EOF'
#!/bin/bash
set -euo pipefail
/bin/wait4path /nix/store &>/dev/null
WRAPPER_EOF
        echo "exec $activate_path" >> "$wrapper"
        chmod +x "$wrapper"
        chown "$real_user:staff" "$wrapper"

        # Update plist to use wrapper
        if /usr/libexec/PlistBuddy \
            -c "Delete :ProgramArguments" \
            -c "Add :ProgramArguments array" \
            -c "Add :ProgramArguments:0 string $wrapper" \
            "$ACTIVATE_PLIST"; then
            echo "  updated ProgramArguments: $(basename "$ACTIVATE_PLIST")"
        else
            echo "  error: failed to update ProgramArguments: $(basename "$ACTIVATE_PLIST")" >&2
            failures=$((failures + 1))
        fi

        # Refresh LaunchServices registration
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$NIX_APP" 2> /dev/null || true
    fi
else
    echo "  activate-system already uses wrapper"
fi

# Sign all app stubs with real Apple Development identity
# This must run as the real user to access keychain
echo "BTM: signing app stubs..."
if [[ -d "$STUBS_DIR" ]]; then
    # Fix ownership (wrapper binaries are copied as root during darwin-rebuild)
    chown -R "$real_user:staff" "$STUBS_DIR"

    for app in "$STUBS_DIR"/*.app; do
        [[ -d "$app" ]] || continue
        app_name=$(basename "$app")
        if sudo -u "$real_user" codesign -fs "$CODESIGN_ID" --deep "$app"; then
            echo "  signed: $app_name"
        else
            echo "  error: codesign failed for $app_name (exit code: $?)" >&2
            failures=$((failures + 1))
        fi
    done
else
    echo "  no stubs directory found: $STUBS_DIR"
fi

# Unregister the stubs' /nix/store source copies from LaunchServices. They
# share the stub's bundle id but are unsigned with no executable; when one is
# registered (seen after a stub rebuild), BTM resolves the id to it and files
# the stub's items under the cert's developer name instead of the app.
echo "BTM: unregistering /nix/store stub copies..."
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
while IFS= read -r store_app; do
    [[ -n "$store_app" ]] || continue
    sudo -u "$real_user" "$LSREGISTER" -u "$store_app" && echo "  unregistered: $store_app"
done < <(sudo -u "$real_user" "$LSREGISTER" -dump 2> /dev/null |
    sed -n 's|^path: *\(/nix/store/[^ ]*\.app\) (0x[0-9a-f]*)$|\1|p' | sort -u)

# Third-party user agents: point AssociatedBundleIdentifiers at the vendor's
# app (same Team ID) so BTM folds the helper into the app's row instead of a
# separate developer row. Vendors rewrite these plists, so re-apply each run.
# BTM fixes an item's parent row when it first records the item; a later
# plist edit updates the stored association but never moves the row (not even
# across a reboot). So after editing, unload the agent and keep its plist out
# of the way until BTM forgets the item, then load it again so BTM records it
# fresh under the app (see .claude/btm.md gotcha 6).
echo "BTM: grouping third-party agents..."
AGENT_DIR="$real_home/Library/LaunchAgents"
real_uid=$(id -u "$real_user")

reregister_agent() {
    local label=$1 plist=$2 parked="$2.btm-regroup" n=0
    launchctl bootout "gui/$real_uid/$label" 2> /dev/null || true
    mv "$plist" "$parked"
    # Ctrl-C during the wait must not leave the agent parked for good
    trap 'mv "$parked" "$plist" 2> /dev/null' EXIT INT TERM
    # BTM drops the record within a minute or two of the plist vanishing.
    until ! sfltool dumpbtm 2> /dev/null | grep -q "Identifier: 8.$label\$" || [[ $n -ge 40 ]]; do
        sleep 3
        n=$((n + 1))
    done
    mv "$parked" "$plist"
    trap - EXIT INT TERM
    launchctl bootstrap "gui/$real_uid" "$plist" 2> /dev/null || true
    if [[ $n -ge 40 ]]; then
        echo "  warning: BTM still lists $label after 120s; it may stay under the developer row" >&2
        return 1
    fi
}
THIRD_PARTY=(
    "com.dropbox.DropboxUpdater.wake:com.getdropbox.dropbox"
    "com.valvesoftware.steamclean:com.valvesoftware.steam"
)
for entry in "${THIRD_PARTY[@]}"; do
    label=${entry%%:*} bundle=${entry#*:}
    plist="$AGENT_DIR/$label.plist"
    [[ -f "$plist" ]] || continue
    current=$(/usr/libexec/PlistBuddy -c "Print :AssociatedBundleIdentifiers:0" "$plist" 2> /dev/null || true)
    if [[ "$current" == "$bundle" ]]; then
        echo "  already grouped: $label"
        continue
    fi
    # As the user: PlistBuddy rewrites the file, and root would take ownership.
    sudo -u "$real_user" /usr/libexec/PlistBuddy -c "Delete :AssociatedBundleIdentifiers" "$plist" 2> /dev/null || true
    if sudo -u "$real_user" /usr/libexec/PlistBuddy \
        -c "Add :AssociatedBundleIdentifiers array" \
        -c "Add :AssociatedBundleIdentifiers:0 string $bundle" \
        "$plist"; then
        echo "  grouped: $label -> $bundle"
        reregister_agent "$label" "$plist" && echo "  re-registered with BTM: $label"
    else
        echo "  error: failed to group $label" >&2
        failures=$((failures + 1))
    fi
done

if [[ $failures -gt 0 ]]; then
    echo "BTM: done with $failures error(s)" >&2
    exit 1
fi
echo "BTM: done"
