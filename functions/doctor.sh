INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(jq)
_check_preamble || return 0

# doctor [<ssh-host>] [<section> | quick | audit] — verify per-machine state that hm can't fully manage.
#
#   doctor              every section: hm, accounts, server, machine
#   doctor <section>    one of them (doctor hm)
#   doctor quick        local checks only: no network, under a second
#   doctor audit        slow scans that rarely change (a push URL to a work org); never part of plain doctor
#   doctor <ssh-host>   that machine's own doctor over ssh (doctor work, doctor work quick; hm pulled there);
#                       keychain-backed checks say "can't tell" there, as the login keychain stays locked over ssh
#
# The checks run at once, each network command under a time limit, and print in a fixed order.
# Companion checklist: docs/manual-setup.md (add new items there first,
# then a check here, then automate where possible).
#
# ● ok   ✗ a problem, counted (doctor returns 1)   ▲ can't tell, or a hint; not counted
#
# One function per check below (_doctor_plan lists them by section); each adds to _issues (dynamic scope).
doctor() {
    _help "$0" "$@" && return 0
    local _host="" _mode=""
    case "$#:${1-}:${2-}" in
        0::) ;;
        *:-* | 1:: | 2::* | 2:*:) _host=- ;;
        1:*) if _doctor_is_mode "$1"; then _mode=$1; else _host=$1; fi ;;
        2:*) if ! _doctor_is_mode "$1" && _doctor_is_mode "$2"; then _host=$1 _mode=$2; else _host=-; fi ;;
        *) _host=- ;;
    esac
    if [ "$_host" = - ]; then
        echo "usage: doctor [<ssh-host>] [hm|accounts|server|machine|quick|audit]" >&2
        return 2
    fi
    if [ -n "$_host" ]; then
        _doctor_remote "$_host" "$_mode"
        return
    fi
    _doctor_local "$_mode"
}

# _doctor_is_mode <word>: true for a section name, quick or audit
_doctor_is_mode() {
    case "$1" in hm | accounts | server | machine | quick | audit) return 0 ;; esac
    return 1
}

# _doctor_local [mode]: the title, then every check the mode picks at once, printed in plan order.
# One subshell holds it all: its traps and variables never reach the caller's shell, job control
# is off in it (no job notices), and on a terminal Ctrl-C reaches every check in it.
_doctor_local() {
    local _mode=${1-} _plan _doctor_quick="" _doctor_dir="" _doctor_pids=() _rc _stamp
    [ "$_mode" = quick ] && _doctor_quick=1
    # none: every section but audit; quick: the q lines but audit; else: that section
    _plan=$(_doctor_plan | awk -v m="$_mode" '
        (m == "" && $1 != "audit") || (m == "quick" && $1 != "audit" && $3 == "q") ||
        (m != "" && m != "quick" && $1 == m)')
    _header "hm doctor ($HM_PROFILE${_mode:+, $_mode})"
    if [ -z "$_plan" ]; then
        _warn "no $_mode checks on this machine"
        return 0
    fi
    _doctor_dir=$(mktemp -d "${TMPDIR:-/tmp}/hm-doctor.XXXXXX") || return 1
    (
        # here, not in _doctor_run: an EXIT trap set in a function runs after its locals are gone
        trap _doctor_cleanup EXIT
        trap 'kill "${_doctor_pids[@]}" 2> /dev/null; exit 130' INT TERM HUP
        # stdout first: exit flushes it, which would raise PIPE again, forever
        trap 'exec > /dev/null 2>&1; kill "${_doctor_pids[@]}" 2> /dev/null; exit 141' PIPE
        _doctor_run "$_plan"
    )
    _rc=$?
    # an audit that ran to its end (0 or 1, not interrupted) resets _doctor_audit_age's reminder
    if [ "$_mode" = audit ] && [ "$_rc" -le 1 ]; then
        _stamp=$(_doctor_audit_stamp)
        mkdir -p "${_stamp%/*}" && touch "$_stamp"
    fi
    return "$_rc"
}

# _doctor_run <plan>: start every check, then print them in order; returns 1 when any counted a problem.
# <n>.out is check n's stdout and stderr; <n>.n its issue count, written last, so also "finished".
_doctor_run() {
    # each check counts into its own copy of _issues (a subshell), so the runner sums into _total
    local _sec _chk _q _n=0 _last="" _pend _c _total=0 _issues=0
    while read -r _sec _chk _q; do
        _n=$((_n + 1))
        (
            trap - INT # a background job ignores SIGINT where job control is off, and so would its commands
            "_doctor_$_chk"
            echo "$_issues" > "$_doctor_dir/$_n.n"
        ) > "$_doctor_dir/$_n.out" 2>&1 < /dev/null & # ssh reads stdin: it would eat the plan
        _doctor_pids+=($!)
    done <<< "$1"
    _n=0
    while read -r _sec _chk _q; do
        _n=$((_n + 1))
        [ "$_sec" = "$_last" ] || _doctor_section "$_sec"
        _last=$_sec _pend=""
        if [ -t 1 ] && [ ! -e "$_doctor_dir/$_n.n" ]; then _task "${_chk//_/ }…" && _pend=1; fi
        wait "${_doctor_pids[$_n]}" 2> /dev/null
        [ -n "$_pend" ] && printf '\r\033[K'
        cat "$_doctor_dir/$_n.out"
        if _c=$(cat "$_doctor_dir/$_n.n" 2> /dev/null); then
            _total=$((_total + _c))
        else
            _warn "${_chk//_/ }: can't tell (the check did not finish)"
        fi
    done <<< "$1"

    printf '\n'
    if [ "$_total" -eq 0 ]; then
        _done "all checks passed"
    else
        _fail "$_total issue(s) need attention"
        return 1
    fi
}

# _doctor_cleanup: remove the run's directory (only a path doctor made)
_doctor_cleanup() {
    case "$_doctor_dir" in */hm-doctor.*) /bin/rm -rf -- "$_doctor_dir" ;; esac
}

# _doctor_plan: "<section> <check> <q|->" per line, in print order, for this machine
# (q = also in doctor quick). Linux runs a subset: ft (personal) and hetzner (server,
# which checks its own health).
_doctor_plan() {
    echo "hm hm_repo q"
    echo "hm hm_applied q"
    [ "$HM_TAG" = MAC ] && echo "accounts claude q"
    [ "$HM_PROFILE" = SERVER ] || echo "accounts gh -"
    echo "accounts key q"
    [ "$HM_PROFILE" = SERVER ] || echo "accounts github_ssh -"
    [ "$HM_PROFILE" = SERVER ] || echo "accounts github_signing -"
    [ "$HM_PROFILE" = SERVER ] || echo "accounts wakatime q"
    [ "$HM_TAG" = MAC ] && echo "accounts apps q"
    [ "$HM_TAG$HM_PROFILE" = MACPERSONAL ] && echo "server hetzner -"
    [ "$HM_PROFILE" = SERVER ] && echo "server server q"
    if [ "$HM_TAG" = MAC ]; then
        echo "machine shortcuts q"
        echo "machine alfred q"
        echo "machine touchid q"
    fi
    [ "$HM_PROFILE" = SERVER ] || echo "machine disk q"
    [ "$HM_TAG" = MAC ] && echo "machine jobs q"
    [ "$HM_TAG$HM_PROFILE" = MACPERSONAL ] && echo "machine backups q"
    [ "$HM_PROFILE" = SERVER ] || echo "machine reboot q"
    [ "$HM_TAG" = MAC ] && echo "machine audit_age q"
    [ "$HM_TAG" = MAC ] && echo "audit pushurl -"
    return 0
}

# _doctor_section <word>: the rule and title a section prints under
_doctor_section() {
    local _title=$1
    case "$1" in
        accounts) _title="accounts & keys" ;;
        machine) _title="this machine" ;;
    esac
    printf '\n%b──%b %b%s%b\n' "$_C_CYAN" "$_C_RESET" "$_C_BOLD" "$_title" "$_C_RESET"
}

# _doctor_remote <host> [mode]: that machine's own doctor, its status passed back. The mode is
# one of _doctor_is_mode's fixed words, so nothing foreign reaches the remote shell.
_doctor_remote() {
    local _rc
    if ! ssh -o BatchMode=yes -o ConnectTimeout=10 "$1" true 2> /dev/null; then
        echo "doctor: $1 unreachable" >&2
        return 1
    fi
    ssh -o BatchMode=yes "$1" "zsh -lc 'source \"\$HM/scripts/source.sh\" && doctor${2:+ $2}'"
    _rc=$?
    [ "$_rc" -eq 127 ] && echo "doctor: $1 has no doctor (pull hm on $1)" >&2
    return "$_rc"
}

# _doctor_locked: true over ssh on a Mac whose login keychain is locked, where the
# keychain-backed checks (gh login, signing key, Claude login) can't tell
_doctor_locked() {
    [ "$HM_TAG" = MAC ] && [ -n "${SSH_CONNECTION-}" ] &&
        ! security show-keychain-info "$HOME/Library/Keychains/login.keychain-db" > /dev/null 2>&1
}

# _doctor_bad <message> [fix line]…: one counted problem (✗) and how to fix it
_doctor_bad() {
    _fail "$1"
    shift
    local _fix
    for _fix in "$@"; do _item "$_fix"; done
    _issues=$((_issues + 1))
}

# _doctor_within <seconds> <command…>: run it with stdin passed on; past <seconds> it is killed and
# the status is 124. Any other status above 125 comes back as 1 (lesson 2026-12-23: a function ending
# a pipeline must not return 128+). The only way a check may reach the network or a slow daemon.
_doctor_within() {
    local _secs=$1 _pid _timer _sleep _rc
    shift
    (
        trap - INT
        "$@"
    ) <&0 &
    _pid=$!
    (
        sleep "$_secs" &
        _sleep=$!
        trap 'kill $_sleep 2> /dev/null; exit 0' TERM INT
        wait $_sleep && kill "$_pid" 2> /dev/null
    ) > /dev/null 2>&1 < /dev/null &
    _timer=$!
    wait "$_pid"
    _rc=$?
    kill "$_timer" 2> /dev/null
    wait "$_timer" 2> /dev/null
    [ "$_rc" -eq 143 ] && return 124
    [ "$_rc" -gt 125 ] && return 1
    return "$_rc"
}

# --- hm itself: the repo is committed, pushed and pulled, and this machine runs what it holds

# _doctor_hm_repo [repo]: uncommitted, not pushed, behind ($HM by default)
_doctor_hm_repo() {
    local _hm=${1:-$HM} _stale="" _st _tracked _untracked _ahead _behind _what="" _fixes=()
    if [ -n "${_doctor_quick-}" ]; then
        _stale=" (as of the last fetch)"
    else
        GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=5' GIT_TERMINAL_PROMPT=0 \
            _doctor_within 10 git -C "$_hm" fetch -q > /dev/null 2>&1 || _stale=" (as of the last fetch)"
    fi
    if ! git -C "$_hm" rev-parse -q --verify '@{upstream}' > /dev/null 2>&1; then
        _warn "hm repo: can't tell (no upstream branch)"
        return 0
    fi
    _st=$(git -C "$_hm" status --porcelain 2> /dev/null)
    _untracked=$(printf '%s\n' "$_st" | grep -c '^??')
    _tracked=$(printf '%s\n' "$_st" | grep -c -v -e '^??' -e '^$')
    _ahead=$(git -C "$_hm" rev-list --count '@{upstream}..HEAD' 2> /dev/null)
    _behind=$(git -C "$_hm" rev-list --count 'HEAD..@{upstream}' 2> /dev/null)
    if [ "$_tracked$_untracked$_ahead$_behind" = 0000 ]; then
        _done "hm repo (clean, pushed, up to date${_stale:+ as of the last fetch})"
        return 0
    fi
    [ "$_tracked" -gt 0 ] && _what="$_what, $_tracked uncommitted"
    [ "$_untracked" -gt 0 ] && _what="$_what, $_untracked untracked"
    if [ "$_tracked" -gt 0 ] || [ "$_untracked" -gt 0 ]; then
        _fixes+=("commit (or drop) them: flakes only see tracked files")
    fi
    [ "$_ahead" -gt 0 ] && _what="$_what, $_ahead not pushed" _fixes+=("run: git -C \$HM push")
    if [ "$_behind" -gt 0 ]; then
        _what="$_what, $_behind behind$_stale"
        if [ "$HM_TAG" = LINUX ]; then _fixes+=("run: hmpll, then re"); else _fixes+=("run: re (it pulls first)"); fi
    fi
    _doctor_bad "hm repo: ${_what#, }" "${_fixes[@]}"
}

# _doctor_hm_applied [repo] [generation link] [fallback profile] [system link]: the home-manager
# generation this machine runs is the one the repo's working tree evaluates to (exact, no rebuild).
# Defaults: $HM, this user's two home-manager links and the nix-darwin system profile.
_doctor_hm_applied() {
    local _state="${XDG_STATE_HOME:-$HOME/.local/state}"
    local _hm=${1:-$HM} _link=${2:-$_state/home-manager/gcroots/current-home} \
        _profile=${3:-$_state/nix/profiles/home-manager} _sys=${4:-/nix/var/nix/profiles/system} \
        _m _applied _want _darwin="" _rc=0 _since _c
    _m=$(printf '%s' "$HM_NAME" | tr '[:upper:]' '[:lower:]')
    if ! command -v nix > /dev/null 2>&1; then
        _warn "hm applied: can't tell (nix not on PATH)"
        return 0
    fi
    _applied=$(readlink "$_link" 2> /dev/null) || _applied=$(readlink -f "$_profile" 2> /dev/null)
    if [ -z "$_applied" ]; then
        _warn "hm applied: can't tell (no generation link at $(_tildify "$_link"))"
        return 0
    fi
    if ! _want=$(_doctor_hm_eval "$_hm" "$_m" "homeConfigurations.$_m.activationPackage.outPath"); then
        _warn "hm applied: can't tell (${_want:-nix eval failed})"
        return 0
    fi
    if [ "$_want" != "$_applied" ] && [ "$HM_TAG" = MAC ]; then
        _darwin=$(_doctor_hm_eval "$_hm" "$_m" "darwinConfigurations.$_m.config.home-manager.users.$USER.home.activationPackage.outPath")
        _rc=$?
    fi
    if [ "$_want" = "$_applied" ]; then
        _done "hm applied (generation matches the repo)"
    elif [ "$_rc" -eq 2 ]; then
        _warn "hm applied: can't tell ($_darwin)"
    elif [ "$_rc" -eq 0 ] && [ "$_darwin" = "$_applied" ]; then
        _done "hm applied (applied by sure)"
    else
        [ -L "$_link" ] || _link=$_profile
        _since=$(_doctor_mtime "$_link")
        local _commits=()
        if [ -n "$_since" ]; then
            while read -r _c; do
                [ -n "$_c" ] && _commits+=("$_c")
            done <<< "$(git -C "$_hm" log -5 --since="@$_since" --format='%h %s' 2> /dev/null)"
        fi
        _doctor_bad "hm not applied: a rebuild would change this machine" "run: re" "${_commits[@]}"
    fi
    [ "$HM_TAG" = MAC ] && _doctor_hm_system "$_hm" "$_sys"
    return 0
}

# _doctor_hm_eval <repo> <machine> <flake attr>: the attr's outPath, or the first error line and
# status 1. Cached per HEAD and working-tree diff, so only the first run after a change pays ~4 s.
# doctor quick never evaluates: on a cache miss it prints why and returns 2.
_doctor_hm_eval() {
    local _hm=$1 _attr=$3 _cache="${XDG_CACHE_HOME:-$HOME/.cache}/hm/doctor-want-$2" _key _out
    _key="$(git -C "$_hm" rev-parse HEAD 2> /dev/null)-$(git -C "$_hm" diff HEAD 2> /dev/null | cksum | cut -d' ' -f1)"
    if [ "$(head -1 "$_cache" 2> /dev/null)" = "$_key" ]; then
        _out=$(awk -v a="$_attr" 'NR > 1 && $1 == a { print $2; exit }' "$_cache")
        [ -n "$_out" ] && printf '%s' "$_out" && return 0
    fi
    if [ -n "${_doctor_quick-}" ]; then
        printf 'not evaluated since the last change; run: doctor hm'
        return 2
    fi
    if [ "$(head -1 "$_cache" 2> /dev/null)" != "$_key" ]; then
        mkdir -p "${_cache%/*}" && printf '%s\n' "$_key" > "$_cache"
    fi
    if ! _out=$(nix eval --offline --raw "$_hm#$_attr" 2> "$_cache.err"); then
        grep -m1 'error:' "$_cache.err" | sed 's/^[[:space:]]*//'
        return 1
    fi
    printf '%s %s\n' "$_attr" "$_out" >> "$_cache"
    printf '%s' "$_out"
}

# _doctor_hm_system <repo> <system link>: a hint (Mac) at commits since the last `sure` that only it applies
_doctor_hm_system() {
    # What `sure` alone applies: keep in step with what darwin.nix imports
    local _paths=(darwin.nix profiles lib modules/services scripts/btm-patch-nix.sh)
    local _hm=$1 _since _n _c
    _since=$(_doctor_mtime "$2")
    [ -n "$_since" ] || return 0
    _n=$(git -C "$_hm" rev-list --count --since="@$_since" HEAD -- "${_paths[@]}" 2> /dev/null)
    [ "${_n:-0}" -gt 0 ] || return 0
    _warn "$_n commit(s) since the last sure ($(/bin/date -r "$_since" +%Y-%m-%d)) touch the system half"
    while read -r _c; do
        _item "$_c"
    done <<< "$(git -C "$_hm" log -5 --since="@$_since" --format='%h %s' -- "${_paths[@]}")"
    _item "run: sure"
}

# _doctor_mtime <path>: its own mtime (a link's, not its target's) in epoch seconds
_doctor_mtime() {
    if [ "$HM_TAG" = LINUX ]; then stat -c %Y "$1" 2> /dev/null; else /usr/bin/stat -f %m "$1" 2> /dev/null; fi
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
        _doctor_bad "window tiling shortcuts (ids:$_bad)" "fix: git -C \$HM pull && re"
    fi
}

_doctor_alfred() {
    # --- Alfred: Powerpack license
    if [ -n "$(find "$HOME/Library/Application Support/Alfred" -maxdepth 1 -name 'powerpack.*.dat' 2> /dev/null | head -1)" ]; then
        _done "Alfred Powerpack license"
    else
        _doctor_bad "Alfred Powerpack license" "Alfred → Powerpack tab → enter license (in password manager)"
    fi

    # --- Alfred: prefs folder = the private alfred-workflows git repo (modules/apps/alfred.nix)
    local _alfred_dir="${XDG_CONFIG_HOME:-$HOME/.config}/alfred/Alfred.alfredpreferences"
    local _alfred_prefs
    _alfred_prefs=$(jq -r '.current // empty' "$HOME/Library/Application Support/Alfred/prefs.json" 2> /dev/null)
    if [ ! -d "$_alfred_dir/.git" ]; then
        _doctor_bad "Alfred prefs repo missing" "run: re (activation clones it; quit Alfred first if it is running)"
    elif [ "$_alfred_prefs" != "$_alfred_dir" ]; then
        _doctor_bad "Alfred prefs folder (${_alfred_prefs:-unset})" "quit Alfred, run: re (activation points prefs.json at ~/.config/alfred)"
    elif [ -n "$(git -C "$_alfred_dir" status --porcelain 2> /dev/null | head -1)" ] ||
        [ -n "$(git -C "$_alfred_dir" log --oneline '@{upstream}..' 2> /dev/null | head -1)" ]; then
        _doctor_bad "Alfred prefs repo has unsynced changes" "run: tsync (commits, pulls and pushes it on both Macs)"
    else
        _done "Alfred prefs repo (git-synced, clean)"
    fi
}

# --- Claude Code: installed + logged in (creds live in the keychain)
_doctor_claude() {
    if ! command -v claude > /dev/null 2>&1; then
        _doctor_bad "Claude Code binary" "fix: re (activation installs it)"
    elif security dump-keychain 2> /dev/null | grep -q "Claude Code-credentials"; then
        _done "Claude Code installed + logged in"
    elif _doctor_locked; then
        _warn "Claude Code login: can't tell (keychain locked over ssh)"
    else
        _doctor_bad "Claude Code login" "run: claude → /login"
    fi
}

# --- GitHub CLI auth: both accounts, darrenkuro active (docs/git-auth.md). The work
# account only lends git its token for 42pedago/42learners, so it is never made active.
# Linux needs darrenkuro alone.
_doctor_gh() {
    local _gh _want=(darrenkuro pedago42tirana) _login="   (pedago42tirana first, darrenkuro last)"
    [ "$HM_TAG" = LINUX ] && _want=(darrenkuro) _login=""
    _gh=$(_doctor_within 8 gh auth status --json hosts --jq \
        '.hosts["github.com"][]? | "\(.login) \(.active) \(.state)"' 2> /dev/null)
    if [ $? -eq 124 ]; then
        _warn "gh login: can't tell (no answer in 8s)"
    elif [ -z "$_gh" ] && _doctor_locked; then
        _warn "gh login: can't tell (keychain locked over ssh)"
    elif [ -z "$_gh" ]; then
        _doctor_bad "gh: no github.com login" \
            "run: gh auth login -h github.com -p https -w$_login"
    else
        local _acct _bad=""
        for _acct in "${_want[@]}"; do
            printf '%s\n' "$_gh" | grep -q "^$_acct [a-z]* success$" || _bad="$_bad $_acct"
        done
        if [ -n "$_bad" ] && _doctor_locked; then
            _warn "gh login:$_bad: can't tell (keychain locked over ssh)"
        elif [ -n "$_bad" ]; then
            _doctor_bad "gh: not logged in:$_bad" \
                "run: gh auth login -h github.com -p https -w   (then gh auth switch -u darrenkuro if it changed the active account)"
        elif ! printf '%s\n' "$_gh" | grep -q '^darrenkuro true '; then
            _doctor_bad "gh: active account is not darrenkuro" "run: gh auth switch -u darrenkuro"
        elif [ "$HM_TAG" = LINUX ]; then
            _done "gh: darrenkuro active"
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

# _doctor_key_show: how to print the public key for pasting into GitHub
_doctor_key_show() {
    if [ "$HM_TAG" = LINUX ]; then printf 'cat %s' "$(_doctor_key_path)"; else printf 'pbcopy < %s' "$(_doctor_key_path)"; fi
}

# --- SSH key: used for GitHub auth + commit signing and the hetzner deploy user
_doctor_key() {
    local _key
    _key=$(_doctor_key_path)
    if [ -f "$_key" ]; then
        _done "ssh key present (${_key/#$HOME/~})"
    else
        _doctor_bad "ssh key (${_key/#$HOME/~} missing)" \
            "run: ssh-keygen -t ed25519 -f ${_key%.pub} (README) — or fix sshKey for this machine in flake.nix"
    fi
}

# --- GitHub SSH auth with that key (not on the server: it never talks to GitHub)
_doctor_github_ssh() {
    local _out
    _out=$(_doctor_within 8 ssh -o BatchMode=yes -o ConnectTimeout=5 -T git@github.com 2>&1)
    if [ $? -eq 124 ]; then
        _warn "GitHub SSH auth: can't tell (no answer in 8s)"
    elif printf '%s\n' "$_out" | grep -q "successfully authenticated"; then
        _done "GitHub SSH auth"
    else
        _doctor_bad "GitHub SSH auth" "GitHub → Settings → SSH and GPG keys → New SSH key → Authentication Key ($(_doctor_key_show))"
    fi
}

# --- Signing-key registration is what makes commits show "Verified". The per-user
# list is public, so the gh token needs no extra scope.
_doctor_github_signing() {
    local _keys
    _keys=$(_doctor_within 8 gh api users/darrenkuro/ssh_signing_keys --jq '.[].key' 2> /dev/null)
    if [ $? -eq 124 ]; then
        _warn "GitHub signing key registration: can't tell (no answer in 8s)"
    elif printf '%s\n' "$_keys" | grep -qF "$(cut -d' ' -f1,2 "$(_doctor_key_path)" 2> /dev/null)"; then
        _done "GitHub signing key registered"
    elif _doctor_locked; then
        _warn "GitHub signing key registration: can't tell (keychain locked over ssh)"
    else
        _doctor_bad "GitHub signing key registration" "GitHub → Settings → SSH and GPG keys → New SSH key → Signing Key ($(_doctor_key_show))"
    fi
}

# An explicit remote pushurl skips the work-org push block (git.nix pushInsteadOf): flag any.
# fd walks the ~100,000 directories in about a second (find took five).
_doctor_pushurl() {
    local _pushurls _f _fixes=()
    if ! command -v fd > /dev/null 2>&1; then
        _warn "push URLs: can't tell (fd not on PATH)"
        return 0
    fi
    _pushurls=$(fd -HI -t d --prune -E node_modules '^\.git$' "$HOME/Documents" "$HOME/.config" \
        -X grep -lE '^[[:space:]]*pushurl[[:space:]]*=.*github\.com[:/](42pedago|42learners)/' '{}/config' 2> /dev/null)
    if [ -z "$_pushurls" ]; then
        _done "no push URL to a work org"
    else
        while read -r _f; do
            _fixes+=("${_f%/.git/config}: git config --unset-all remote.<name>.pushurl")
        done <<< "$_pushurls"
        _doctor_bad "push URL to a work org (skips the push block)" "${_fixes[@]}"
    fi
}

# Personal server — the work profile never needs it. One ssh round trip of read-only
# commands answers the login and the health checks (the probe's own limits add up to 20 s).
_doctor_hetzner() {
    local _hz
    _hz=$(_doctor_server_probe |
        _doctor_within 15 ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new hetzner sh -s 2> /dev/null)
    if [ $? -eq 124 ]; then
        _warn "hetzner: can't tell (no answer in 15s)"
        return 0
    fi
    if ! printf '%s\n' "$_hz" | grep -qx ok; then
        _doctor_bad "hetzner ssh (deploy)" \
            "append $(_doctor_key_path) to deploy's ~/.ssh/authorized_keys on hetzner (from an already-authorized machine)"
        return
    fi
    _done "hetzner ssh (deploy)"
    _doctor_server_report hetzner "$_hz"
}

# --- On the server itself (hetzner): the same probe, run locally
_doctor_server() {
    _doctor_server_report "$(printf '%s' "$HM_NAME" | tr '[:upper:]' '[:lower:]')" "$(_doctor_server_probe | sh -s 2> /dev/null)"
}

# The read-only POSIX script a server runs for its health: one fact per line, "?" marks a
# part it couldn't read. "flag <line>" passes on each non-ok check of the status store
# (dev/server-infra scripts/status); no status-get installed there: no flag lines.
_doctor_server_probe() {
    cat << 'EOF'
echo ok
if u=$(timeout 5 systemctl --failed --no-legend --plain 2> /dev/null); then
    printf '%s\n' "$u" | awk 'NF { print "unit", $1 }'
else echo "unit ?"; fi
if c=$(timeout 5 docker ps -a --format '{{.Names}}\t{{.State}}\t{{.Status}}' 2> /dev/null); then
    printf '%s\n' "$c" | awk -F'\t' 'NF { n++ } NF && ($2 != "running" || $3 ~ /unhealthy/) { print "ctr", $1, "(" $3 ")" } END { print "ctrs", n + 0 }'
else echo "ctr ?"; fi
df -P / 2> /dev/null | awk 'NR == 2 { sub("%", "", $5); print "disk", $5 }'
if [ -e /var/run/reboot-required ]; then
    echo reboot
    sort -u /var/run/reboot-required.pkgs 2> /dev/null | head -3 | sed 's/^/rpkg /'
fi
s=$(command -v status-get 2> /dev/null) || s=$HOME/.local/bin/status-get
if [ -x "$s" ]; then timeout 10 "$s" --flags 2> /dev/null | sed 's/^/flag /'; fi
EOF
}

# _doctor_server_report <label> <probe output>: the health lines for one server
_doctor_server_report() {
    local _label=$1 _hz=$2 _line _hzbad=() _hzok="" _hzunread=() _disk="" _ctrs="" _units="" _reboot="" _rpkgs=""
    local _hzflags=() _hzflagfail=""
    if ! printf '%s\n' "$_hz" | grep -qx ok; then
        _warn "$_label health: can't tell (the probe gave no answer)"
        return
    fi
    while read -r _line; do
        case "$_line" in
            "unit ?") _hzunread+=(systemd) ;;
            "ctr ?") _hzunread+=(docker) ;;
            unit\ *) _hzbad+=("failed unit: ${_line#unit }") _units=failed ;;
            ctr\ *) _hzbad+=("container: ${_line#ctr }") ;;
            ctrs\ *) _ctrs=${_line#ctrs } ;;
            disk\ *) _disk=${_line#disk } ;;
            reboot) _reboot=pending ;;
            rpkg\ *) _rpkgs="$_rpkgs, ${_line#rpkg }" ;;
            flag\ *)
                _hzflags+=("${_line#flag }")
                [ "${_line#flag warn }" != "$_line" ] || _hzflagfail=yes
                ;;
        esac
    done <<< "$_hz"
    [[ " ${_hzunread[*]} " == *" systemd "* ]] || [ -n "$_units" ] || _hzok="$_hzok, no failed units"
    [ -n "$_ctrs" ] && _hzok="$_hzok, $_ctrs container(s) up"
    if [ -z "$_disk" ]; then
        _hzunread+=(disk)
    elif [ "$_disk" -ge 85 ]; then
        _hzbad+=("root disk $_disk% used (flag at 85%)")
    else
        _hzok="$_hzok, disk $_disk%"
    fi
    if [ ${#_hzbad[@]} -eq 0 ]; then
        [ -n "$_hzok" ] && _done "$_label health (${_hzok#, })"
    else
        _doctor_bad "$_label health${_hzok:+ (${_hzok#, })}" "${_hzbad[@]}" \
            "fixes go through dev/server-infra (.claude/todo.md)"
    fi
    [ ${#_hzunread[@]} -gt 0 ] && _warn "$_label health: can't tell ${_hzunread[*]} (no answer from the probe)"
    # the status store's own checks, as status-get wrote them: ✗ if any fails, ▲ if all only warn
    if [ -n "$_hzflagfail" ]; then
        _doctor_bad "$_label status: ${#_hzflags[@]} check(s) not ok" "${_hzflags[@]}"
    elif [ ${#_hzflags[@]} -gt 0 ]; then
        _warn "$_label status: ${#_hzflags[@]} check(s) not ok"
        for _line in "${_hzflags[@]}"; do _item "$_line"; done
    fi
    if [ -n "$_reboot" ]; then
        _warn "$_label: reboot pending${_rpkgs:+ (${_rpkgs#, })}"
        _item "pick a window, then run: dev/server-infra/scripts/hetzner-reboot.sh"
    fi
    return 0
}

# --- System disk: under 10% free slows Spotlight, Time Machine and nix builds.
# Linux: the filesystem holding $HOME.
_doctor_disk() {
    local _free _vol=/System/Volumes/Data _name="the Data volume" _fix="run: clean, or see the disk task (~/Documents/tasks/2026-12-disk)"
    [ "$HM_TAG" = LINUX ] && _vol=$HOME _name="\$HOME" _fix="run: clean"
    _free=$(df -Pk "$_vol" 2> /dev/null | awk 'NR == 2 { printf "%d %.0f", 100 - $5, $4 / 1048576 }')
    if [ -z "$_free" ]; then
        _warn "disk: can't tell (df gave nothing for $_name)"
    elif [ "${_free%% *}" -lt 10 ]; then
        _doctor_bad "disk: ${_free#* } GB free (${_free%% *}%)" "$_fix"
    else
        _done "disk: ${_free#* } GB free (${_free%% *}%)"
    fi
}

# --- Scheduled jobs: each com.darrenkuro.* agent the active nix-darwin generation
# (modules/services/*/darwin.nix) or home-manager one (launchd.agents) declares. Loaded, last
# exit 0, log written within twice its period (StartInterval, else the coarsest
# StartCalendarInterval key). None here → no line. Arguments: the two folders, for the tests.
# -H: both link LaunchAgents/ itself (nix-darwin when it holds any agent).
_doctor_jobs() {
    local _agents=${1:-/run/current-system/user/Library/LaunchAgents} \
        _hm_agents=${2:-${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/gcroots/current-home/LaunchAgents} \
        _plist _label _job _out _code _st _log _every _age
    if [ ! -d "$_agents" ]; then
        _warn "scheduled jobs: can't tell (no $_agents)"
    fi
    while read -r _plist; do
        [ -n "$_plist" ] || continue
        _label=${_plist##*/}
        _label=${_label%.plist}
        _job="job ${_label#com.darrenkuro.}"
        if ! _out=$(launchctl print "gui/$UID/$_label" 2> /dev/null); then
            _doctor_bad "$_job: not loaded" "run: launchctl bootstrap gui/\$UID ~/Library/LaunchAgents/$_label.plist"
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
            _doctor_bad "$_job: last exit $_code" "read: tail $(_tildify "${_log:-?}")"
        elif [ -z "$_every" ] || [ -z "$_log" ]; then
            _done "$_job (loaded, $_st)"
        elif [ -z "$_age" ]; then
            # never ran: the installed plist says since when (written when it is added or changed)
            _age=$(/usr/bin/stat -f %m "$HOME/Library/LaunchAgents/$_label.plist" 2> /dev/null)
            [ -n "$_age" ] && _age=$(($(date +%s) - _age))
            if [ "${_age:-0}" -gt $((2 * _every)) ]; then
                _doctor_bad "$_job: never ran, installed $(_span "$_age") ago (runs every $(_span "$_every"))" \
                    "run: launchctl kickstart gui/\$UID/$_label"
            else
                _warn "$_job: no log yet at $(_tildify "$_log")"
            fi
        elif [ "$_age" -gt $((2 * _every)) ]; then
            _doctor_bad "$_job: log last written $(_span "$_age") ago (runs every $(_span "$_every"))" \
                "read: launchctl print gui/\$UID/$_label; tail $(_tildify "$_log")"
        else
            _done "$_job ($_st, log $(_span "$_age") old, every $(_span "$_every"))"
        fi
    done <<< "$(find -H "$_agents" "$_hm_agents" -maxdepth 1 -name 'com.darrenkuro.*.plist' 2> /dev/null)"
}

# --- Backups: flag the newest archive past 35 days (anki-backup runs by hand, mostly
# through `backup` every 3 weeks; the nightly logbook-backup writes only after a change,
# _doctor_jobs watches the job).
# anki-backup copies with cp -p, so its mtime is when Anki wrote the backup.
_doctor_backups() {
    local _bk_kind _dir _newest _days _bk="" _bkbad=() _fixes=()
    for _bk_kind in "anki backup-*.colpkg" "logbook *logbook-[0-9]*"; do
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
        for _bk_kind in "${_bkbad[@]}"; do _fixes+=("$_bk_kind → run: ${_bk_kind%%:*}-backup"); done
        _doctor_bad "backups older than 35 days" "${_fixes[@]}"
    elif [ -n "$_bk" ]; then
        _done "backups (newest: ${_bk#, } old)"
    fi
}

# --- WakaTime API key (secret — never in the repo; nothing tracks without it)
_doctor_wakatime() {
    if grep -q "^api_key" "${WAKATIME_HOME:-$HOME/.local/state/wakatime}/.wakatime.cfg" 2> /dev/null; then
        _done "WakaTime API key"
    else
        _doctor_bad "WakaTime API key" "printf '[settings]\\napi_key = <key>\\n' > \$WAKATIME_HOME/.wakatime.cfg — key at wakatime.com/api-key"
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
        _doctor_bad "Touch ID: no fingerprint enrolled" "System Settings → Touch ID & Password → Add Fingerprint (Secure Enclave, never syncs)"
    fi
}

# --- Pending reboot, a hint (▲, never counted). Linux: the distro's reboot-required flag.
# Mac: a macOS update waiting for a restart, or 14 days of uptime.
_doctor_reboot() {
    if [ "$HM_TAG" = LINUX ]; then
        [ -e /var/run/reboot-required ] || return 0
        local _pkgs
        _pkgs=$(sort -u /var/run/reboot-required.pkgs 2> /dev/null | head -3 | tr '\n' ' ')
        _pkgs=${_pkgs% }
        _warn "reboot pending${_pkgs:+ (${_pkgs// /, })}"
        return 0
    fi
    local _titles="" _boot _days
    [ -n "${_doctor_quick-}" ] || _titles=$(_doctor_within 5 softwareupdate --list --no-scan 2> /dev/null |
        awk '/Action: restart/ { sub(/.*Title: /, ""); sub(/, Version:.*/, ""); printf "%s%s", sep, $0; sep = ", " }')
    [ -n "$_titles" ] && _warn "macOS update waiting for a restart: $_titles"
    _boot=$(sysctl -n kern.boottime 2> /dev/null | sed -n 's/^{ sec = \([0-9]*\).*/\1/p')
    [ -n "$_boot" ] || return 0
    _days=$((($(date +%s) - _boot) / 86400))
    [ "$_days" -ge 14 ] && _warn "up $_days days, restart when convenient"
    return 0
}

# _doctor_audit_stamp: the file doctor audit touches when it ends
_doctor_audit_stamp() { printf '%s/hm/doctor-audit' "${XDG_STATE_HOME:-$HOME/.local/state}"; }

# --- doctor audit is never part of plain doctor: a hint (▲) once it is a month old, so the
# check guarding the work-org push block still runs now and then
_doctor_audit_age() {
    local _t _days
    _t=$(_doctor_mtime "$(_doctor_audit_stamp)")
    if [ -z "$_t" ]; then
        _warn "audit: never run"
    else
        _days=$((($(date +%s) - _t) / 86400))
        [ "$_days" -gt 30 ] || return 0
        _warn "audit: last run ${_days}d ago"
    fi
    _item "run: doctor audit"
}

# Each app only where it is installed (the work iMac has no Dropbox app).
_doctor_apps() {
    local _n _slack="$HOME/Library/Application Support/Slack/storage/root-state.json"
    if [ -d /Applications/Slack.app ]; then
        _n=$(jq -r '.workspaces | length' "$_slack" 2> /dev/null)
        if [ ! -f "$_slack" ] || [ "$_n" = 0 ]; then
            _doctor_bad "Slack: not signed in" "open Slack and sign in to each workspace"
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
            _doctor_bad "Dropbox: not linked" "open Dropbox and sign in"
        elif ! pgrep -xq Dropbox; then
            _doctor_bad "Dropbox: linked but not running" "open -a Dropbox"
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
            _doctor_bad "Brave Sync off in profile(s):$_off" \
                "in that profile: brave://settings/braveSync/setup → join the chain, turn on Sync everything"
        fi
    fi
}
