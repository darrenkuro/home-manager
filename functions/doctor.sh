INSTALL_TAG=(MAC)
REQUIRED_TOOLS=(jq)
_check_preamble || return 0

# doctor — verify per-machine state that hm can't fully manage.
# Companion checklist: docs/manual-setup.md (add new items there first,
# then a check here, then automate where possible).
#
# One function per area below; each adds to doctor's local _issues (dynamic scope).
doctor() {
    local _issues=0

    _header "hm doctor ($HM_PROFILE)"

    _doctor_shortcuts
    _doctor_alfred
    _doctor_claude
    _doctor_gh
    _doctor_key
    _doctor_pushurl
    [ "$HM_PROFILE" = PERSONAL ] && _doctor_hetzner
    _doctor_disk
    _doctor_jobs
    [ "$HM_PROFILE" = PERSONAL ] && _doctor_backups
    _doctor_wakatime
    _doctor_touchid
    _doctor_apps

    printf '\n'
    if [ "$_issues" -eq 0 ]; then
        _done "all checks passed"
    else
        _skip "$_issues issue(s) need attention"
    fi
}

# --- Window tiling shortcuts (managed by modules/system/symbolic-hotkeys.nix)
_doctor_shortcuts() {
    local _pair _id _want _cur _bad=""
    for _pair in \
        "237 [92,42,786432]" \
        "240 [65535,123,9175040]" \
        "241 [65535,124,9175040]" \
        "242 [65535,126,9175040]" \
        "243 [65535,125,9175040]"; do
        _id=${_pair%% *}
        _want=${_pair#* }
        _cur=$(defaults export com.apple.symbolichotkeys - 2> /dev/null |
            plutil -extract "AppleSymbolicHotKeys.$_id.value.parameters" json -o - - 2> /dev/null)
        [ "$_cur" = "$_want" ] || _bad="$_bad $_id"
    done
    if [ -z "$_bad" ]; then
        _done "window tiling shortcuts (Fill + Halves)"
    else
        _skip "window tiling shortcuts (ids:$_bad)"
        _item "fix: git -C \$HM pull && re"
        _issues=$((_issues + 1))
    fi
}

_doctor_alfred() {
    # --- Alfred: Powerpack license
    if [ -n "$(find "$HOME/Library/Application Support/Alfred" -maxdepth 1 -name 'powerpack.*.dat' 2> /dev/null | head -1)" ]; then
        _done "Alfred Powerpack license"
    else
        _skip "Alfred Powerpack license"
        _item "Alfred → Powerpack tab → enter license (in password manager)"
        _issues=$((_issues + 1))
    fi

    # --- Alfred: prefs folder = the private alfred-workflows git repo (modules/apps/alfred.nix)
    local _alfred_dir="${XDG_CONFIG_HOME:-$HOME/.config}/alfred/Alfred.alfredpreferences"
    local _alfred_prefs
    _alfred_prefs=$(jq -r '.current // empty' "$HOME/Library/Application Support/Alfred/prefs.json" 2> /dev/null)
    if [ ! -d "$_alfred_dir/.git" ]; then
        _skip "Alfred prefs repo missing"
        _item "run: re (activation clones it; quit Alfred first if it is running)"
        _issues=$((_issues + 1))
    elif [ "$_alfred_prefs" != "$_alfred_dir" ]; then
        _skip "Alfred prefs folder (${_alfred_prefs:-unset})"
        _item "quit Alfred, run: re (activation points prefs.json at ~/.config/alfred)"
        _issues=$((_issues + 1))
    elif [ -n "$(git -C "$_alfred_dir" status --porcelain 2> /dev/null | head -1)" ] ||
        [ -n "$(git -C "$_alfred_dir" log --oneline '@{upstream}..' 2> /dev/null | head -1)" ]; then
        _skip "Alfred prefs repo has unsynced changes"
        _item "run: tsync (commits, pulls and pushes it on both Macs)"
        _issues=$((_issues + 1))
    else
        _done "Alfred prefs repo (git-synced, clean)"
    fi
}

# --- Claude Code: installed + logged in (creds live in the keychain)
_doctor_claude() {
    if ! command -v claude > /dev/null 2>&1; then
        _skip "Claude Code binary"
        _item "fix: re (activation installs it)"
        _issues=$((_issues + 1))
    elif security dump-keychain 2> /dev/null | grep -q "Claude Code-credentials"; then
        _done "Claude Code installed + logged in"
    else
        _skip "Claude Code login"
        _item "run: claude → /login"
        _issues=$((_issues + 1))
    fi
}

# --- GitHub CLI auth: both accounts, darrenkuro active (docs/git-auth.md). The work
# account only lends git its token for 42pedago/42learners, so it is never made active.
_doctor_gh() {
    local _gh
    _gh=$(gh auth status --json hosts --jq \
        '.hosts["github.com"][]? | "\(.login) \(.active) \(.state)"' 2> /dev/null)
    if [ -z "$_gh" ]; then
        _skip "gh: no github.com login (or the keychain is locked over SSH)"
        _item "run: gh auth login -h github.com -p https -w   (pedago42tirana first, darrenkuro last)"
        _issues=$((_issues + 1))
    else
        local _acct _bad=""
        for _acct in darrenkuro pedago42tirana; do
            printf '%s\n' "$_gh" | grep -q "^$_acct [a-z]* success$" || _bad="$_bad $_acct"
        done
        if [ -n "$_bad" ]; then
            _skip "gh: not logged in:$_bad"
            _item "run: gh auth login -h github.com -p https -w   (then gh auth switch -u darrenkuro if it changed the active account)"
            _issues=$((_issues + 1))
        elif ! printf '%s\n' "$_gh" | grep -q '^darrenkuro true '; then
            _skip "gh: active account is not darrenkuro"
            _item "run: gh auth switch -u darrenkuro"
            _issues=$((_issues + 1))
        else
            _done "gh: darrenkuro active, pedago42tirana logged in (git fetch only)"
        fi
    fi
}

# The per-machine SSH key (flake.nix `machines.<m>.sshKey`), read from git so this
# can't drift from git.nix
_doctor_key_path() {
    local _key
    _key=$(git config --get user.signingKey)
    printf '%s' "${_key/#\~/$HOME}"
}

# --- SSH key: used for GitHub auth + commit signing and the hetzner deploy user
_doctor_key() {
    local _key
    _key=$(_doctor_key_path)
    if [ -f "$_key" ]; then
        _done "ssh key present (${_key/#$HOME/~})"
    else
        _skip "ssh key (${_key/#$HOME/~} missing)"
        _item "run: ssh-keygen -t ed25519 -f ${_key%.pub} (README) — or fix sshKey for this machine in flake.nix"
        _issues=$((_issues + 1))
    fi
    if ssh -o BatchMode=yes -o ConnectTimeout=5 -T git@github.com 2>&1 | grep -q "successfully authenticated"; then
        _done "GitHub SSH auth"
    else
        _skip "GitHub SSH auth"
        _item "GitHub → Settings → SSH and GPG keys → New SSH key → Authentication Key (pbcopy < $_key)"
        _issues=$((_issues + 1))
    fi
    # Signing-key registration is what makes commits show "Verified". The per-user
    # list is public, so the gh token needs no extra scope.
    if gh api users/darrenkuro/ssh_signing_keys --jq '.[].key' 2> /dev/null | grep -qF "$(cut -d' ' -f1,2 "$_key" 2> /dev/null)"; then
        _done "GitHub signing key registered"
    else
        _skip "GitHub signing key registration"
        _item "GitHub → Settings → SSH and GPG keys → New SSH key → Signing Key (pbcopy < $_key)"
        _issues=$((_issues + 1))
    fi
}

# An explicit remote pushurl skips the work-org push block (git.nix pushInsteadOf): flag any
_doctor_pushurl() {
    local _pushurls _f
    _pushurls=$(find "$HOME/Documents" "$HOME/.config" -name node_modules -prune -o -name .git -type d -prune \
        -exec sh -c 'for d; do printf "%s/config\n" "$d"; done' sh {} + 2> /dev/null |
        tr '\n' '\0' | xargs -0 grep -lE '^[[:space:]]*pushurl[[:space:]]*=.*github\.com[:/](42pedago|42learners)/' 2> /dev/null)
    if [ -z "$_pushurls" ]; then
        _done "no push URL to a work org"
    else
        _skip "push URL to a work org (skips the push block)"
        while read -r _f; do
            _item "${_f%/.git/config}: git config --unset-all remote.<name>.pushurl"
        done <<< "$_pushurls"
        _issues=$((_issues + 1))
    fi
}

# Personal server — the work profile never needs it. One ssh round trip of read-only
# commands answers the login and the health checks; "?" marks a part it couldn't read.
_doctor_hetzner() {
    local _hz _key
    _key=$(_doctor_key_path)
    _hz=$(ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new hetzner sh -s 2> /dev/null << 'EOF'
echo ok
if u=$(timeout 5 systemctl --failed --no-legend --plain 2> /dev/null); then
    printf '%s\n' "$u" | awk 'NF { print "unit", $1 }'
else echo "unit ?"; fi
if c=$(timeout 5 docker ps -a --format '{{.Names}}\t{{.State}}\t{{.Status}}' 2> /dev/null); then
    printf '%s\n' "$c" | awk -F'\t' 'NF { n++ } NF && ($2 != "running" || $3 ~ /unhealthy/) { print "ctr", $1, "(" $3 ")" } END { print "ctrs", n + 0 }'
else echo "ctr ?"; fi
df -P / 2> /dev/null | awk 'NR == 2 { sub("%", "", $5); print "disk", $5 }'
[ -e /var/run/reboot-required ] && echo reboot
EOF
    )
    if ! printf '%s\n' "$_hz" | grep -qx ok; then
        _skip "hetzner ssh (deploy)"
        _item "append $_key to deploy's ~/.ssh/authorized_keys on hetzner (from an already-authorized machine)"
        _issues=$((_issues + 1))
    else
        _done "hetzner ssh (deploy)"
        local _line _hzbad=() _hzok="" _hzunread=() _disk="" _ctrs=""
        while read -r _line; do
            case "$_line" in
                "unit ?") _hzunread+=(systemd) ;;
                "ctr ?") _hzunread+=(docker) ;;
                unit\ *) _hzbad+=("failed unit: ${_line#unit }") ;;
                ctr\ *) _hzbad+=("container: ${_line#ctr }") ;;
                ctrs\ *) _ctrs=${_line#ctrs } ;;
                disk\ *) _disk=${_line#disk } ;;
                reboot) _hzbad+=("reboot pending (/var/run/reboot-required)") ;;
            esac
        done <<< "$_hz"
        [[ " ${_hzunread[*]} " == *" systemd "* ]] || _hzok="$_hzok, no failed units"
        [ -n "$_ctrs" ] && _hzok="$_hzok, $_ctrs container(s) up"
        if [ -z "$_disk" ]; then
            _hzunread+=(disk)
        elif [ "$_disk" -ge 85 ]; then
            _hzbad+=("root disk $_disk% used (flag at 85%)")
        else
            _hzok="$_hzok, disk $_disk%"
        fi
        if [ ${#_hzbad[@]} -eq 0 ]; then
            [ -n "$_hzok" ] && _done "hetzner health (${_hzok#, })"
        else
            _skip "hetzner health${_hzok:+ (${_hzok#, })}"
            for _line in "${_hzbad[@]}"; do _item "$_line"; done
            _item "fixes go through dev/server-infra (.claude/todo.md)"
            _issues=$((_issues + 1))
        fi
        [ ${#_hzunread[@]} -gt 0 ] && _warn "hetzner health: can't tell ${_hzunread[*]} (no answer over ssh)"
    fi
}

# --- System disk: under 10% free slows Spotlight, Time Machine and nix builds
_doctor_disk() {
    local _free
    _free=$(df -Pk /System/Volumes/Data 2> /dev/null | awk 'NR == 2 { printf "%d %.0f", 100 - $5, $4 / 1048576 }')
    if [ -z "$_free" ]; then
        _warn "disk: can't tell (df gave nothing for the Data volume)"
    elif [ "${_free%% *}" -lt 10 ]; then
        _skip "disk: ${_free#* } GB free (${_free%% *}%)"
        _item "run: clean, or see the disk task (~/Documents/tasks/2026-12-disk)"
        _issues=$((_issues + 1))
    else
        _done "disk: ${_free#* } GB free (${_free%% *}%)"
    fi
}

# --- Scheduled jobs: each com.darrenkuro.* agent the active nix-darwin generation declares
# (modules/services/*/darwin.nix). Loaded, last exit 0, log written within twice its period
# (StartInterval, else the coarsest StartCalendarInterval key). None here → no line.
# -H: nix-darwin links LaunchAgents/ itself when it holds any agent.
_doctor_jobs() {
    local _agents=/run/current-system/user/Library/LaunchAgents _plist _label _job _out _code _st _log _every _age
    if [ ! -d "$_agents" ]; then
        _warn "scheduled jobs: can't tell (no $_agents)"
        return
    fi
    while read -r _plist; do
        [ -n "$_plist" ] || continue
        _label=${_plist##*/}
        _label=${_label%.plist}
        _job="job ${_label#com.darrenkuro.}"
        if ! _out=$(launchctl print "gui/$UID/$_label" 2> /dev/null); then
            _skip "$_job: not loaded"
            _item "run: launchctl bootstrap gui/\$UID ~/Library/LaunchAgents/$_label.plist"
            _issues=$((_issues + 1))
            continue
        fi
        _code=$(printf '%s\n' "$_out" | sed -n 's/^[[:space:]]*last exit code = //p' | head -1)
        _log=$(plutil -extract StandardOutPath raw -o - "$_plist" 2> /dev/null)
        _every=$(plutil -extract StartInterval raw -o - "$_plist" 2> /dev/null) ||
            _every=$(plutil -extract StartCalendarInterval json -o - "$_plist" 2> /dev/null | jq -r '
                [if type == "array" then .[] else . end | keys[]] |
                if index("Month") then 31622400 elif index("Day") then 2678400
                elif index("Weekday") then 604800 elif index("Hour") then 86400 else 3600 end' 2> /dev/null)
        _age="" _st="exit $_code"
        [ "$_code" = "(never exited)" ] && _st="not exited yet"
        [ -f "$_log" ] && _age=$(($(date +%s) - $(/usr/bin/stat -f %m "$_log")))
        if [ -z "$_code" ]; then
            _warn "$_job: can't tell (launchctl print shows no last exit code)"
        elif [ "$_code" != 0 ] && [ "$_code" != "(never exited)" ]; then
            _skip "$_job: last exit $_code"
            _item "read: tail $(_tildify "${_log:-?}")"
            _issues=$((_issues + 1))
        elif [ -z "$_every" ] || [ -z "$_log" ]; then
            _done "$_job (loaded, $_st)"
        elif [ -z "$_age" ]; then
            _warn "$_job: can't tell (no log at $(_tildify "$_log"))"
        elif [ "$_age" -gt $((2 * _every)) ]; then
            _skip "$_job: log last written $(_span "$_age") ago (runs every $(_span "$_every"))"
            _item "read: launchctl print gui/\$UID/$_label; tail $(_tildify "$_log")"
            _issues=$((_issues + 1))
        else
            _done "$_job ($_st, log $(_span "$_age") old, every $(_span "$_every"))"
        fi
    done <<< "$(find -H "$_agents" -maxdepth 1 -name 'com.darrenkuro.*.plist' 2> /dev/null)"
}

# --- Backups run by hand (monthly reminder): flag the newest archive past 35 days.
# anki-backup copies with cp -p, so its mtime is when Anki wrote the backup.
_doctor_backups() {
    local _bk_kind _dir _newest _days _bk="" _bkbad=()
    for _bk_kind in "anki backup-*.colpkg" "logbook logbook-[0-9]*.db"; do
        _dir="$_BACKUP_ROOT/${_bk_kind%% *}"
        if [ ! -d "$_dir" ]; then
            _warn "${_bk_kind%% *}-backup: can't tell (no $(_tildify "$_dir"); Dropbox not synced?)"
            continue
        fi
        _newest=$(find "$_dir" -maxdepth 1 -name "${_bk_kind#* }" -exec /usr/bin/stat -f %m {} + 2> /dev/null | sort -n | tail -1)
        if [ -z "$_newest" ]; then
            _bkbad+=("${_bk_kind%% *}: no archive in $(_tildify "$_dir")")
            continue
        fi
        _days=$((($(date +%s) - _newest) / 86400))
        if [ "$_days" -gt 35 ]; then
            _bkbad+=("${_bk_kind%% *}: newest archive ${_days}d old")
        else
            _bk="$_bk, ${_bk_kind%% *} ${_days}d"
        fi
    done
    if [ ${#_bkbad[@]} -gt 0 ]; then
        _skip "backups older than 35 days"
        for _bk_kind in "${_bkbad[@]}"; do _item "$_bk_kind → run: ${_bk_kind%%:*}-backup"; done
        _issues=$((_issues + 1))
    elif [ -n "$_bk" ]; then
        _done "backups (newest: ${_bk#, } old)"
    fi
}

# --- WakaTime API key (secret — never in the repo; nothing tracks without it)
_doctor_wakatime() {
    if grep -q "^api_key" "${WAKATIME_HOME:-$HOME/.local/state/wakatime}/.wakatime.cfg" 2> /dev/null; then
        _done "WakaTime API key"
    else
        _skip "WakaTime API key"
        _item "printf '[settings]\\napi_key = <key>\\n' > \$WAKATIME_HOME/.wakatime.cfg — key at wakatime.com/api-key"
        _issues=$((_issues + 1))
    fi
}

# --- Sign-ins that never sync. These read apps' private files, so a file whose layout
# changed gives "can't tell" (▲, not counted), never a false issue.
_doctor_touchid() {
    local _n
    _n=$(bioutil -c 2> /dev/null | sed -n 's/.*:[[:space:]]*\([0-9][0-9]*\) biometric.*/\1/p' | head -1)
    if [ -z "$_n" ]; then
        _warn "Touch ID: can't tell (bioutil gave no count)"
    elif [ "$_n" -gt 0 ]; then
        _done "Touch ID ($_n fingerprint(s))"
    else
        _skip "Touch ID: no fingerprint enrolled"
        _item "System Settings → Touch ID & Password → Add Fingerprint (Secure Enclave, never syncs)"
        _issues=$((_issues + 1))
    fi
}

# Each app only where it is installed (the work iMac has no Dropbox app).
_doctor_apps() {
    local _n _slack="$HOME/Library/Application Support/Slack/storage/root-state.json"
    if [ -d /Applications/Slack.app ]; then
        _n=$(jq -r '.workspaces | length' "$_slack" 2> /dev/null)
        if [ ! -f "$_slack" ] || [ "$_n" = 0 ]; then
            _skip "Slack: not signed in"
            _item "open Slack and sign in to each workspace"
            _issues=$((_issues + 1))
        elif [ -z "$_n" ]; then
            _warn "Slack: can't tell (root-state.json layout changed)"
        else
            _done "Slack signed in ($_n workspace(s))"
        fi
    fi

    if [ -d /Applications/Dropbox.app ]; then
        _n=$(jq -r '[.[] | .path // empty] | length' "$HOME/.dropbox/info.json" 2> /dev/null)
        if [ -z "$_n" ] && [ -f "$HOME/.dropbox/info.json" ]; then
            _warn "Dropbox: can't tell (info.json layout changed)"
        elif [ "${_n:-0}" = 0 ]; then
            _skip "Dropbox: not linked"
            _item "open Dropbox and sign in"
            _issues=$((_issues + 1))
        elif ! pgrep -xq Dropbox; then
            _skip "Dropbox: linked but not running"
            _item "open -a Dropbox"
            _issues=$((_issues + 1))
        else
            _done "Dropbox linked and running"
        fi
    fi

    # Brave Sync is per browser profile; each must be in the chain with "Sync everything",
    # except one named "personal", which may stay off.
    local _brave="$HOME/Library/Application Support/BraveSoftware/Brave-Browser" _p _state _off=""
    if [ -d "/Applications/Brave Browser.app" ] && [ -d "$_brave" ]; then
        while read -r _p; do
            _state=$(jq -r '"\(.profile.name // "?")\t\(.sync.has_setup_completed // false)\t\(.sync.keep_everything_synced // false)"' \
                "$_p/Preferences" 2> /dev/null)
            [ -z "$_state" ] && {
                _off="$_off ${_p##*/}(can't read)"; continue
            }
            [ "$(printf '%s' "${_state%%$'\t'*}" | tr '[:upper:]' '[:lower:]')" = personal ] && continue
            [ "${_state#*$'\t'}" = $'true\ttrue' ] || _off="$_off ${_state%%$'\t'*}"
        done <<< "$(find "$_brave" -maxdepth 1 \( -name Default -o -name 'Profile *' \) -type d)"
        if [ -z "$_off" ]; then
            _done "Brave Sync (every profile but personal, Sync everything)"
        else
            _skip "Brave Sync off in profile(s):$_off"
            _item "in that profile: brave://settings/braveSync/setup → join the chain, turn on Sync everything"
            _issues=$((_issues + 1))
        fi
    fi
}
