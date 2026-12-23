#!/usr/bin/env zsh
# Tests for functions/*.sh, plain zsh, no framework.
#
#   zsh -f tests/functions.zsh           run every test
#   zsh -f tests/functions.zsh <name>    only the tests whose name contains <name>
#
# Each test_* function runs in its own subshell with its output captured:
# exit 0 = pass, 77 = skipped, anything else = fail (the output is printed).
# Everything runs inside one throwaway sandbox (HOME and the XDG dirs point
# into it), removed again on exit.

SELF=${0:A}
ROOT=${SELF:h:h} # the repo this file sits in; $HM from the environment is never used
unset HM

SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/hm-tests.XXXXXX") || exit 1
_cleanup() { [[ $SANDBOX == */hm-tests.* ]] && /bin/rm -rf -- "$SANDBOX"; }
trap _cleanup EXIT

export HOME=$SANDBOX/home
export XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache XDG_STATE_HOME=$HOME/.local/state
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"

# ── Helpers ──────────────────────────────────────────────────────────────────

# load <TAG> <PROFILE> <NAME>: source the repo's functions as that machine would
load() {
    HM=$ROOT HM_TAG=$1 HM_PROFILE=$2 HM_NAME=$3
    source "$HM/scripts/source.sh"
}

# plain <text>: <text> without ANSI escapes and carriage returns
plain() {
    setopt localoptions extendedglob
    local s=${1//$'\r'/}
    print -r -- "${s//$'\e'\[[0-9;]#[A-Za-z]/}"
}

# eq <got> <want> <label>: fail the test unless equal
eq() {
    [[ $1 == "$2" ]] && return 0
    printf '%s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"
    exit 1
}

# has <text> <needle>: fail the test unless <text> contains <needle>
has() {
    [[ $1 == *"$2"* ]] && return 0
    printf 'missing: %s\nin:\n%s\n' "$2" "$1"
    exit 1
}

# mac_only: skip the test off macOS (this file also runs on ft and hetzner)
mac_only() { [[ $OSTYPE == darwin* ]] || exit 77; }

# Every tool name listed in a REQUIRED_TOOLS=(…) line of functions/*.sh
required_tools() {
    setopt localoptions extendedglob
    local f line
    local -aU tools
    for f in "$ROOT"/functions/*.sh; do
        for line in "${(@f)$(<$f)}"; do
            [[ $line == (#b)REQUIRED_TOOLS=\((*)\)* ]] && tools+=(${=match[1]})
        done
    done
    print -r -- "${tools[@]}"
}

# ── Tests ────────────────────────────────────────────────────────────────────

# Which public commands each machine gets. Derived from the INSTALL_TAG /
# INSTALL_PROFILE lines of functions/*.sh; with every REQUIRED_TOOLS name
# stubbed, the result does not depend on what this machine has installed.
# normalize_repo_url (gloc.sh) is a known stray helper.
test_load() {
    local -A want=(
        "MAC PERSONAL MAC" "anki-backup anki-restore archive awake backup btreset ccr claude-usage clean clipreset dbx-cloud dbx-local dbx-status doctor git-init gloc lman logbook-backup noise normalize_repo_url pull run search sync-cloud sync-local tidy tsync upgrade vcompress work"
        "MAC WORK MAC-WORK" "archive awake backup ccr claude-usage clean doctor git-init gloc lman noise normalize_repo_url pull run search sync-cloud sync-local tidy upgrade vcompress work"
        "LINUX PERSONAL FT" "clean git-init gloc normalize_repo_url pull run vcompress"
        "LINUX SERVER HETZNER" "clean git-init pull"
    )
    local machine out
    for machine in "${(@k)want}"; do
        out=$(
            local tool
            for tool in $(required_tools); do eval "$tool() { :; }"; done
            local -a before=(${(k)functions})
            load ${=machine} > "$SANDBOX/load.out" 2>&1
            [[ -s $SANDBOX/load.out ]] && { print "printed: $(<$SANDBOX/load.out)"; exit 1; }
            local -a new=(${${(k)functions}:|before})
            print -r -- ${(o)new:#_*}
        ) || { print -r -- "$machine: $out"; exit 1; }
        eq "$out" "${want[$machine]}" "$machine"
    done
}

# _check_preamble: tag gate, profile gate, missing tool, variables cleared
test_preamble() {
    local hm=$SANDBOX/preamble
    mkdir -p "$hm/functions" "$hm/scripts"
    cp "$ROOT/functions/_preamble.sh" "$ROOT/functions/_ui.sh" "$hm/functions/"
    cp "$ROOT/scripts/source.sh" "$hm/scripts/"
    print -r -- 'INSTALL_TAG=(MAC)
REQUIRED_TOOLS=()
_check_preamble || return 0
fmac() { :; }' > "$hm/functions/a-mac.sh"
    print -r -- 'INSTALL_TAG=(MAC LINUX)
INSTALL_PROFILE=(WORK)
REQUIRED_TOOLS=()
_check_preamble || return 0
fwork() { :; }' > "$hm/functions/b-work.sh"
    print -r -- 'INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(hm-test-no-such-tool)
_check_preamble || return 0
fmissing() { :; }' > "$hm/functions/c-missing.sh"
    print -r -- 'INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(hm-test-stub)
_check_preamble || return 0
fall() { :; }' > "$hm/functions/d-all.sh"
    hm-test-stub() { :; }

    local out err
    HM=$hm HM_TAG=LINUX HM_PROFILE=PERSONAL
    source "$hm/scripts/source.sh" > "$SANDBOX/pre.out" 2> "$SANDBOX/pre.err"
    out=$(<$SANDBOX/pre.out) err=$(<$SANDBOX/pre.err)
    eq "$out" "" "stdout"
    local -a lines=("${(@f)err}")
    eq "${#lines}" 1 "one stderr line"
    has "$err" "c-missing.sh"
    has "$err" "hm-test-no-such-tool"
    eq "${+functions[fmac]}" 0 "tag mismatch: fmac absent"
    eq "${+functions[fwork]}" 0 "profile gate: fwork absent"
    eq "${+functions[fmissing]}" 0 "missing tool: fmissing absent"
    eq "${+functions[fall]}" 1 "fall present"
    eq "${+INSTALL_TAG}${+INSTALL_PROFILE}${+REQUIRED_TOOLS}" 000 "gate variables unset"

    HM_PROFILE=WORK
    source "$hm/scripts/source.sh" > /dev/null 2>&1
    eq "${+functions[fwork]}" 1 "profile gate: fwork present for WORK"
}

test_span() {
    source "$ROOT/functions/_ui.sh"
    eq "$(_span 0)" 0m "0"
    eq "$(_span 7199)" 119m "7199"
    eq "$(_span 7200)" 2h "7200"
    eq "$(_span 172799)" 47h "172799"
    eq "$(_span 172800)" 2d "172800"
}

test_tildify() {
    source "$ROOT/functions/_ui.sh"
    eq "$(_tildify "$HOME/a b")" "~/a b" "under HOME"
    eq "$(_tildify /tmp/x)" /tmp/x "outside HOME"
    eq "$(_tildify "$HOME")" "$HOME" "bare HOME"
}

# No function of ours may replace a zsh function of the same name (the old
# _tilde broke ~<TAB>). zsh -f keeps the compiled-in $fpath, which holds the
# completion functions.
test_no_shadow() {
    local tool
    for tool in $(required_tools); do eval "$tool() { :; }"; done
    local -a before=(${(k)functions})
    load MAC PERSONAL MAC > /dev/null 2>&1
    local -a ours=(${${(k)functions}:|before}) clash=()
    local fn dir
    for fn in $ours; do
        for dir in $fpath; do
            [[ -e $dir/$fn ]] && clash+=("$fn ($dir)")
        done
    done
    eq "${clash[*]}" "" "functions that shadow an \$fpath file"
    eq "${+functions[_tilde]}" 0 "_tilde is not defined"
    local -a found=($^fpath/_tilde(N))
    ((${#found})) || exit 77 # this zsh ships no _tilde: nothing to prove
}

# ── Runner ───────────────────────────────────────────────────────────────────

_tests() { # test names in file order
    setopt localoptions extendedglob
    local line
    for line in "${(@f)$(<$SELF)}"; do
        [[ $line == (#b)(test_[a-z0-9_]##)\(\)* ]] && print -r -- "$match[1]"
    done
}

passed=0 failed=0 skipped=0 nl=$'\n'
for t in $(_tests); do
    [[ -n $1 && $t != *"$1"* ]] && continue
    out=$( ($t) 2>&1)
    rc=$?
    case $rc in
        0) passed=$((passed + 1)) && print -r -- "ok    ${t#test_}" ;;
        77) skipped=$((skipped + 1)) && print -r -- "skip  ${t#test_}" ;;
        *)
            failed=$((failed + 1))
            print -r -- "FAIL  ${t#test_} (exit $rc)"
            print -r -- "    ${out//$nl/$nl    }"
            ;;
    esac
done
print -r -- "$passed passed, $failed failed, $skipped skipped"
((failed == 0))
