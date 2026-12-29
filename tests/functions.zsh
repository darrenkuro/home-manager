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

REAL_HOME=$HOME # only to prove no output names it
SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/hm-tests.XXXXXX") || exit 1
SANDBOX=${SANDBOX:A} # resolved (/var → /private/var): tidy prints resolved paths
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

# load_one <file>: source one functions/ file (plus the two shared helpers)
# as a Mac personal machine, without stubbing any tool
load_one() {
    HM=$ROOT HM_TAG=MAC HM_PROFILE=PERSONAL HM_NAME=MAC
    source "$HM/functions/_preamble.sh"
    source "$HM/functions/_ui.sh"
    source "$HM/functions/$1"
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

# stub_tools: define every REQUIRED_TOOLS name as a no-op function
stub_tools() {
    local tool
    for tool in $(required_tools); do eval "$tool() { :; }"; done
}

# zsh's own bookkeeping parameters, which change with every command (a pattern)
skip_params='(_|\?|status|pipestatus|LINENO|RANDOM|SECONDS|EPOCHSECONDS|EPOCHREALTIME|TTYIDLE|funcstack|funcfiletrace|funcsourcetrace|functrace|history|historywords|MATCH|MBEGIN|MEND|match|mbegin|mend|OPTARG|OPTIND|REPLY|reply|ERRNO|PWD|OLDPWD|zsh_eval_context|ZSH_EVAL_CONTEXT|ZSH_SUBSHELL|dirstack|jobdirs|jobstates|jobtexts|parameters|functions|functions_source|dis_functions|dis_functions_source|aliases|galiases|saliases|builtins|commands|options|modules|nameddirs|userdirs|usergroups|widgets|keymaps|patchars|reswords|dis_aliases|dis_galiases|dis_saliases|dis_builtins|dis_patchars|dis_reswords|signals|termcap|terminfo|sysparams|errnos|epochtime|mapfile|langinfo|_comps|_comp_*)'

# snapshot: function and global parameter names, one per line (pure zsh:
# tests stub tools such as grep)
snapshot() {
    local -a _snap=(${(ok)parameters})
    print -rl -- "f:"${^${(ok)functions}} "p:"${^${_snap:#${~skip_params}}}
}

# unchanged <before> <after> <label>: fail with the added and removed names
unchanged() {
    local -a b=("${(@f)1}") a=("${(@f)2}")
    local -a added=(${a:|b}) removed=(${b:|a})
    ((${#added} + ${#removed} == 0)) && return 0
    printf '%s\n  added:   %s\n  removed: %s\n' "$3" "${added[*]}" "${removed[*]}"
    exit 1
}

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

# No test reaches a real host: ssh records its call and fails (a test may redefine it)
ssh() { print -r -- "ssh $*" >> "$SANDBOX/ssh.log"; return 1; }

# ── Tests ────────────────────────────────────────────────────────────────────

# Which public commands each machine gets. Derived from the INSTALL_TAG /
# INSTALL_PROFILE lines of functions/*.sh; with every REQUIRED_TOOLS name
# stubbed, the result does not depend on what this machine has installed.
typeset -A load_want=(
    "MAC PERSONAL MAC" "anki-backup anki-restore archive awake backup biome-archive btreset ccr claude-usage clean clipreset dbx-cloud dbx-local dbx-status doctor git-init gloc lman logbook-backup noise pull run search sync-cloud sync-local tidy tsync upgrade vcompress work"
    "MAC WORK MAC-WORK" "archive awake backup ccr claude-usage clean doctor git-init gloc lman noise pull run search sync-cloud sync-local tidy upgrade vcompress work"
    "LINUX PERSONAL FT" "clean doctor git-init gloc pull run vcompress"
    "LINUX SERVER HETZNER" "clean doctor git-init pull"
)

test_load() {
    local -A want=("${(@kv)load_want}")
    local machine out
    for machine in "${(@k)want}"; do
        out=$(
            stub_tools
            local -a before=(${(k)functions})
            load ${=machine} > "$SANDBOX/load.out" 2>&1
            [[ -s $SANDBOX/load.out ]] && { print "printed: $(<$SANDBOX/load.out)"; exit 1; }
            local -a new=(${${(k)functions}:|before})
            print -r -- ${(o)new:#_*}
        ) || { print -r -- "$machine: $out"; exit 1; }
        eq "$out" "${want[$machine]}" "$machine"
    done
}

# Every command answers -h and --help with its header and status 0, before any
# side effect: the _help call is its first line, and it runs with the tool stubs
# gone and PATH an empty dir, so reaching any other command would show on stderr.
test_help() {
    setopt localoptions extendedglob
    local machine out
    mkdir -p "$SANDBOX/empty-bin"
    for machine in "${(@k)load_want}"; do
        out=$(
            stub_tools
            load ${=machine} > /dev/null 2>&1
            local c flag text first line above
            for c in $(required_tools); do unfunction $c 2> /dev/null; done
            PATH=$SANDBOX/empty-bin
            for c in ${=load_want[$machine]}; do
                first=${${(f)functions[$c]}[1]##[[:space:]]#}
                [[ $first == '_help "$0" "$@" && return 0' ]] || { print -r -- "$c: first line: $first"; exit 1; }
                for flag in --help -h; do
                    text=$($c $flag 2> "$SANDBOX/help.err") || { print -r -- "$c $flag: exit $?"; exit 1; }
                    [[ -s $SANDBOX/help.err ]] && { print -r -- "$c $flag: stderr: $(<$SANDBOX/help.err)"; exit 1; }
                    [[ -n $text && $text != *"no header comment"* ]] || { print -r -- "$c $flag: no help text"; exit 1; }
                    [[ $text == *$c* ]] || { print -r -- "$c $flag: the help text never names $c"; exit 1; }
                done
                # only these answer with their file's first block; anywhere else that block is a helper's
                above=""
                for line in "${(@f)$(<${functions_source[$c]})}"; do
                    [[ $line == "$c() {"* ]] && break
                    above=$line
                done
                [[ $above == \#* || $c == (tsync|dbx-status|dbx-cloud|dbx-local) ]] ||
                    { print -r -- "$c: no comment right above its definition"; exit 1; }
            done
        ) || { print -r -- "$machine: $out"; exit 1; }
    done
}

# The help text: the block right above the definition, else the file's first block;
# no rule lines, no shellcheck directives, no leading #
test_help_text() {
    local hm=$SANDBOX/help
    mkdir -p "$hm"
    print -r -- '# file header — the fallback
#
#   b [x]
b() { _help "$0" "$@" && return 0; print b ran; }

# ─────────────
# a — does a thing
#
# shellcheck disable=SC2016
#   a [-n]
# ─────────────
a() {
    _help "$0" "$@" && return 0
    print a ran
}

# c is not commented
_c_helper() { :; }

c() {
    _help "$0" "$@" && return 0
}' > "$hm/x.sh"
    source "$ROOT/functions/_ui.sh"
    source "$hm/x.sh"
    eq "$(a --help)" $'a — does a thing\n\n  a [-n]' "block above, rules and directive dropped"
    eq "$(b -h)" $'file header — the fallback\n\n  b [x]' "file's first block"
    eq "$(c --help)" "$(b --help)" "empty block falls back past a helper's comment"
    eq "$(a -n --help)" "a ran" "only the first argument asks for help"
    eq "$(a)" "a ran" "no argument"
    _help a x
    eq "$?" 1 "_help without -h"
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
    stub_tools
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

# Every _function is a shared helper or carries its command's name:
# _<word>_… where <word> is the first -separated word of a public command.
test_helper_names() {
    stub_tools
    local -a before=(${(k)functions})
    load MAC PERSONAL MAC > /dev/null 2>&1
    local -a ours=(${${(k)functions}:|before})
    local -a shared=(_check_preamble _header _task _done _fail _skip _warn _item _tildify _span _help _keep_latest _flags _status_put)
    local -A words
    local fn bad=()
    for fn in ${ours:#_*}; do words[${fn%%-*}]=1; done
    for fn in ${(M)ours:#_*}; do
        ((${shared[(Ie)$fn]})) && continue
        [[ $fn == _*_* && -n ${words[${${fn#_}%%_*}]} ]] && continue
        bad+=($fn)
    done
    eq "${(o)bad[*]}" "" "helpers named outside the rule"
}

# No function is defined inside another: every definition in functions/*.sh starts in column 0
test_no_nested_functions() {
    setopt localoptions extendedglob
    local f line
    local -a bad
    for f in "$ROOT"/functions/*.sh; do
        for line in "${(@f)$(<$f)}"; do
            [[ $line == [[:space:]]##(function[[:space:]]##|)[A-Za-z_][A-Za-z0-9_-]#[[:space:]]#\(\)[[:space:]]#\{* ]] &&
                bad+=("${f:t}: ${line##[[:space:]]##}")
        done
    done
    eq "${(F)bad}" "" "functions defined inside a function"
}

test_gloc_repo_url() {
    stub_tools
    load MAC PERSONAL MAC > /dev/null 2>&1
    eq "$(_gloc_repo_url user/repo)" https://github.com/user/repo "user/repo"
    eq "$(_gloc_repo_url '  /user/repo.git ')" https://github.com/user/repo "slash, .git, spaces"
    eq "$(_gloc_repo_url https://github.com/u/r)" https://github.com/u/r "https URL"
    eq "$(_gloc_repo_url git@github.com:u/r.git)" git@github.com:u/r.git "ssh URL"
}

# gloc leaves no function or global parameter behind, on success or failure
test_gloc_leak() {
    stub_tools
    load MAC PERSONAL MAC > /dev/null 2>&1
    local before after rc
    before=$(snapshot)
    gloc a/b > /dev/null 2>&1
    rc=$?
    eq "$rc" 0 "gloc with working git and tokei"
    git() { return 1; }
    gloc a/b > /dev/null 2>&1
    rc=$?
    eq "$rc" 1 "gloc with failing git"
    unfunction git
    git() { :; } # back to the stub the snapshot saw
    after=$(snapshot)
    unchanged "$before" "$after" "functions and parameters after gloc"
}

# archive in a sandbox HOME, Spotlight stubbed to report two scratch folders
test_archive() {
    mac_only
    load_one archive.sh
    mkdir -p "$HOME/_archive" "$HOME/x/_trash"
    mdfind() { print -rl -- "$HOME/_archive" "$HOME/x/_trash"; }
    mdutil() { :; }
    hidden() { (($(printf '%d' "0x$(stat -f %Xf "$1")") & 0x8000)); }
    local out before after
    out=$(plain "$(archive --dry-run 2>&1)")
    has "$out" "~/_archive"
    has "$out" "~/x/_trash"
    hidden "$HOME/_archive" && { print "dry run hid ~/_archive"; exit 1; }
    hidden "$HOME/x/_trash" && { print "dry run hid ~/x/_trash"; exit 1; }
    before=$(snapshot)
    setopt warn_create_global
    archive > "$SANDBOX/archive.out" 2> "$SANDBOX/archive.err"
    unsetopt warn_create_global
    after=$(snapshot)
    unchanged "$before" "$after" "functions and parameters after archive"
    eq "$(<$SANDBOX/archive.err)" "" "archive stderr (warn_create_global)"
    hidden "$HOME/_archive" || { print "~/_archive not hidden"; exit 1; }
    hidden "$HOME/x/_trash" || { print "~/x/_trash not hidden"; exit 1; }
    has "$(plain "$(archive 2>&1)")" "No new folders to hide"
    archive --bogus 2> /dev/null
    eq "$?" 2 "archive --bogus"
}

# ── tidy ─────────────────────────────────────────────────────────────────────
# tidy deletes for real, so its tests run only in a sealed sandbox: a fresh
# HOME under the hm-tests dir, PATH = one dir of links to these harmless tools,
# and every command that could reach outside HOME a stub function. Anything
# else called by name is then "not found", never the real thing (without the
# xcrun stub, tidy would delete the real simulator caches).
tidy_tools=(awk sed grep du cut tail head tr wc readlink ls find cat mkdir sort stat date)
tidy_stubs=(brew xcrun pnpm colima docker nix-collect-garbage diskutil lsof)

# tidy_guard: exit 99 unless the sandbox rule above holds
tidy_guard() {
    [[ $HOME == "$SANDBOX"/*/home && $SANDBOX == */hm-tests.* ]] || { print "guard: HOME $HOME"; exit 99; }
    [[ $PATH == "$SANDBOX/bin" ]] || { print "guard: PATH $PATH"; exit 99; }
    local -a links=("$SANDBOX"/bin/*(N:t))
    [[ "${(j: :)${(@o)links}}" == "${(j: :)${(@o)tidy_tools}}" ]] || { print "guard: bin holds ${links[*]}, want ${tidy_tools[*]}"; exit 99; }
    local t
    for t in $tidy_stubs; do
        [[ $(whence -w $t) == "$t: function" ]] || { print "guard: $t is not a stub"; exit 99; }
    done
    # the seal covers PATH lookups only: tidy.sh may name no absolute path but these
    local -a abs=(${(u)${(f)"$(grep -oE '(^|[[:space:]])/[a-z]+/[A-Za-z0-9/._-]+' "$ROOT/functions/tidy.sh")"}//[[:space:]]/})
    abs=(${abs:#(/bin/rm|/dev/null|/nix/store)})
    ((${#abs})) && { print "guard: tidy.sh names ${abs[*]}"; exit 99; }
}

# tidy_sandbox <name>: fresh HOME, sealed PATH, stubs, tidy loaded, guard passed.
# lsof reports whatever paths are in $open (one per line, absolute).
tidy_sandbox() {
    local t d
    if [[ ! -d $SANDBOX/bin ]]; then
        /bin/mkdir -p "$SANDBOX/bin"
        for t in $tidy_tools; do
            for d in /usr/bin /bin; do
                [[ -x $d/$t ]] && { /bin/ln -s "$d/$t" "$SANDBOX/bin/$t" && break; }
            done
        done
    fi
    HOME=$SANDBOX/$1/home
    /bin/mkdir -p "$HOME"
    PATH=$SANDBOX/bin
    brew() { :; }
    xcrun() { return 1; }
    pnpm() { :; }
    colima() { return 1; }
    docker() { :; }
    nix-collect-garbage() { :; }
    diskutil() { print '   Container Free Space:      100.0 GB (100000000000 Bytes)'; }
    lsof() { local o; for o in ${(f)open}; do print -r -- "n$o"; done; }
    open=
    load_one tidy.sh
    tidy_guard
}

# tidy_home: the fixture tree, with ~/Library/Caches/a/f open
tidy_home() {
    mkdir -p "$HOME/.node-gyp" "$HOME/Library/Caches/a" "$HOME/Library/Caches/b" "$HOME/.cache" "$HOME/.npm"
    print x > "$HOME/.lesshst"
    print x > "$HOME/Library/Caches/a/f"
    print x > "$HOME/Library/Caches/b/f"
    print x > "$HOME/.cache/x"
    print x > "$HOME/.weird"
    open=${HOME:A}/Library/Caches/a/f
    export npm_config_cache=$HOME/.cache/npm
}

test_tidy_dry_run() {
    mac_only
    tidy_sandbox tidy-dry
    tidy_home
    local tree_before out rc
    tree_before=$(find "$HOME" | sort)
    out=$(tidy --dry-run 2>&1)
    rc=$?
    out=$(plain "$out")
    eq "$rc" 0 "tidy --dry-run exit"
    has "$out" "would remove ~/.node-gyp"
    has "$out" "kept 1 in use"
    has "$out" ".npm exists but"
    has "$out" ".weird (unlisted"
    eq "$(find "$HOME" | sort)" "$tree_before" "file tree after a dry run"
    [[ $out == *"$REAL_HOME"/* ]] && { print "output names the real home"; exit 1; }
    return 0
}

test_tidy_usage() {
    mac_only
    tidy_sandbox tidy-usage
    tidy --bogus 2> /dev/null
    eq "$?" 2 "tidy --bogus"
}

test_tidy_real_run() {
    mac_only
    tidy_sandbox tidy-real
    tidy_home
    /bin/rm -f "$HOME/.lesshst"
    /bin/ln -s /nix/store/hm-tests-not-a-path "$HOME/.lesshst"
    local out
    out=$(plain "$(tidy 2>&1)")
    [[ -e $HOME/.node-gyp ]] && { print "~/.node-gyp still there"; exit 1; }
    [[ -L $HOME/.lesshst ]] || { print "the /nix/store symlink was removed"; exit 1; }
    has "$out" "skip ~/.lesshst (home-manager symlink)"
    [[ -e $HOME/Library/Caches/a/f ]] || { print "the open cache entry was removed"; exit 1; }
    [[ -e $HOME/Library/Caches/b ]] && { print "~/Library/Caches/b still there"; exit 1; }
    [[ -d $HOME/Library/Caches ]] || { print "~/Library/Caches itself was removed"; exit 1; }

    open= # lsof lists nothing: in-use entries are unknown, so nothing is cleared
    mkdir -p "$HOME/Library/Caches/c"
    out=$(plain "$(tidy 2>&1)")
    [[ -e $HOME/Library/Caches/c ]] || { print "cleared although lsof listed nothing"; exit 1; }
    has "$out" "✗ ~/Library/Caches not cleared (lsof listed no open files"
}

test_tidy_leak() {
    mac_only
    tidy_sandbox tidy-leak
    tidy_home
    local before after
    before=$(snapshot)
    setopt warn_create_global
    tidy --dry-run > /dev/null 2> "$SANDBOX/tidy.err"
    unsetopt warn_create_global
    after=$(snapshot)
    unchanged "$before" "$after" "functions and parameters after tidy"
    [[ $(<$SANDBOX/tidy.err) == *"created globally"* ]] && { cat "$SANDBOX/tidy.err"; exit 1; }
    return 0
}

test_flags() {
    source "$ROOT/functions/_ui.sh"
    local a=false b=false err
    _flags "x [-a] [--bee]" a=--aa,-a b=--bee -- -a || exit 1
    eq "$a $b" "true false" "-a"
    a=false
    _flags "x [-a] [--bee]" a=--aa,-a b=--bee -- --bee --aa || exit 1
    eq "$a $b" "true true" "--bee --aa"
    a=false b=false
    _flags "x" a=--aa,-a -- || exit 1
    eq "$a" false "no arguments"
    local arg
    for arg in --nope -A --aa,-a "" a; do
        err=$(_flags "x [-a]" a=--aa,-a -- -a "$arg" 2>&1)
        eq "$?" 2 "'$arg' rejected"
        eq "$err" "usage: x [-a]" "'$arg' usage line"
    done
    err=$(_flags "x" a=-a nope=-n -- -a 2>&1)
    eq "$?" 2 "undeclared variable refused"
    eq "$err" "_flags: nope is not declared by the caller" "undeclared variable message"
}

# The seven callers of _flags keep their usage line and exit 2, before any side effect
test_flags_callers() {
    stub_tools
    local f
    for f in tidy archive upgrade backup anki-backup logbook-backup biome-archive; do load_one $f.sh; done
    for f in $(required_tools); do unfunction $f 2> /dev/null; done
    local -A want=(
        tidy "usage: tidy [--dry-run] [--ds-store]"
        archive "usage: archive [--dry-run] [--deep]"
        upgrade "usage: upgrade [--dry-run]"
        backup "usage: backup [--dry-run]"
        anki-backup "usage: anki-backup [--dry-run]"
        logbook-backup "usage: logbook-backup [--dry-run] [--keep] [--accept-smaller]"
        biome-archive "usage: biome-archive [--dry-run] [--force]"
    )
    local c err out
    mkdir -p "$SANDBOX/empty-bin"
    for c in ${(k)want}; do
        out=$(PATH=$SANDBOX/empty-bin; $c -n --bogus 2> "$SANDBOX/flags.err")
        eq "$?" 2 "$c -n --bogus"
        eq "$out$(<$SANDBOX/flags.err)" "${want[$c]}" "$c usage"
    done
    anki-backup() { print -r -- "anki $*"; }
    logbook-backup() { print -r -- "logbook $*"; }
    biome-archive() { print -r -- "biome $*"; }
    ssh() { print -r -- "${@[${@[(i)status-put]},-1]} <$(cat)>" >> "$SANDBOX/flags.ssh"; return 1; }
    : > "$SANDBOX/flags.ssh"
    out=$(plain "$(backup -n)")
    has "$out" "anki --dry-run"
    has "$out" "logbook --dry-run"
    has "$out" "biome --dry-run"
    eq "$(<$SANDBOX/flags.ssh)" "" "backup -n reports nothing"
    out=$(plain "$(backup)")
    has "$out" "anki"
    [[ $out == *--dry-run* ]] && { print "backup without -n passed --dry-run"; exit 1; }
    eq "$(<$SANDBOX/flags.ssh)" "status-put mac backup ok 2073600 - <anki-backup ok, logbook-backup ok, biome-archive ok>" "backup reports"
    : > "$SANDBOX/flags.ssh"
    logbook-backup() { return 3; }
    backup > /dev/null
    eq "$(<$SANDBOX/flags.ssh)" "status-put mac backup fail 2073600 - <anki-backup ok, logbook-backup failed (exit 3), biome-archive ok>" "backup reports a failure"
}

# ── backups ──────────────────────────────────────────────────────────────────

# _keep_latest keeps the <n> newest by mtime; with too few files, or none, it deletes nothing
test_keep_latest() {
    source "$ROOT/functions/_ui.sh"
    local d=$SANDBOX/keep out
    mkdir -p "$d"
    touch -t 202601010000 "$d/a 1"
    touch -t 202601020000 "$d/b 2"
    touch -t 202601040000 "$d/c 3" # newest, though not last by name
    touch -t 202601030000 "$d/d 4"
    out=$(_keep_latest 2 "$d"/*)
    eq "$out" $'pruned : b 2\npruned : a 1' "pruned lines, oldest last"
    eq "$(print -r -- "$d"/*(:t))" "c 3 d 4" "the two newest stay"
    eq "$(_keep_latest 2 "$d"/*)" "" "two files, n=2"
    eq "$(_keep_latest 2 "$d/c 3")" "" "one file"
    cd "$d" || exit 1
    eq "$(_keep_latest 1)" "" "no file (ls would list the cwd)"
    local bad
    for bad in "" 0 -1 x; do
        _keep_latest "$bad" "$d"/* 2> /dev/null
        eq "$?" 2 "count '$bad' refused"
    done
    eq "$(print -r -- "$d"/*(:t))" "c 3 d 4" "nothing deleted after"
}

# _status_put: personal profile only, host from $HM_NAME, message on stdin, always 0
test_status_put() {
    source "$ROOT/functions/_ui.sh"
    ssh() { print -r -- "$*" > "$SANDBOX/ssh.args"; cat > "$SANDBOX/ssh.in"; return 1; }
    local msg=$'a "b" \'c\' $(touch x); second'
    HM_PROFILE=PERSONAL HM_NAME=MAC _status_put backup ok 60 "$msg"
    eq "$?" 0 "offline returns 0"
    eq "$(<$SANDBOX/ssh.args)" "-o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 hetzner status-put mac backup ok 60 -" "ssh arguments"
    eq "$(<$SANDBOX/ssh.in)" "$msg" "message on stdin"
    : > "$SANDBOX/ssh.args"
    HM_PROFILE=WORK HM_NAME=MAC-WORK _status_put backup ok 60 x
    eq "$?" 0 "work returns 0"
    eq "$(<$SANDBOX/ssh.args)" "" "work sends nothing"
}

# anki-backup prunes for real inside the sandbox: 2 stay; a real run reports its result
# to the status store, a dry run or a usage error does not
test_anki_backup() {
    mac_only
    load_one anki-backup.sh
    ((${+functions[anki-backup]})) || exit 77 # rsync missing
    [[ $_BACKUP_ROOT == "$SANDBOX"/* && $_ANKI_PROFILE == "$SANDBOX"/* ]] || { print "guard: $_BACKUP_ROOT"; exit 99; }
    local dst=$_BACKUP_ROOT/anki out calls=$SANDBOX/ssh.calls
    ssh() { print -r -- "${@[${@[(i)status-put]},-1]} <$(cat)>" >> "$calls"; return 1; }
    anki-backup 2> /dev/null && { print "no backups yet, yet anki-backup succeeded"; exit 1; }
    anki-backup --bogus 2> /dev/null
    eq "$(<$calls)" "status-put mac anki-backup fail 3024000 - <exit 1>" "anki failure reported, usage error not"
    : > "$calls"
    mkdir -p "$_ANKI_PROFILE/backups" "$_ANKI_PROFILE/collection.media" "$dst"
    print m > "$_ANKI_PROFILE/collection.media/m.mp3"
    print new > "$_ANKI_PROFILE/backups/backup-2026-01-05.colpkg"
    touch -t 202601050000 "$_ANKI_PROFILE/backups/backup-2026-01-05.colpkg" # cp -p keeps it
    local day
    for day in 01 02 03; do
        print old > "$dst/backup-2026-01-$day.colpkg"
        touch -t 2026010${day#0}0000 "$dst/backup-2026-01-$day.colpkg"
    done
    out=$(anki-backup --dry-run)
    eq "$(print -r -- "$dst"/*.colpkg(:t))" "backup-2026-01-01.colpkg backup-2026-01-02.colpkg backup-2026-01-03.colpkg" "anki dry run keeps all"
    eq "$(<$calls)" "" "anki dry run reports nothing"
    out=$(anki-backup) || { print -r -- "$out"; exit 1; }
    eq "$(<$calls)" "status-put mac anki-backup ok 3024000 - <backup-2026-01-05.colpkg>" "anki ok reported"
    : > "$calls"
    has "$out" "pruned : backup-2026-01-02.colpkg"
    has "$out" "pruned : backup-2026-01-01.colpkg"
    eq "$(print -r -- "$dst"/*.colpkg(:t))" "backup-2026-01-03.colpkg backup-2026-01-05.colpkg" "anki keeps 2"
}

# biome-archive on invented copies: each part by its own date, --force, --dry-run, one closing line
test_biome_archive() {
    mac_only # BSD date
    load_one biome-archive.sh
    ((${+functions[biome-archive]})) || exit 77 # python3 missing
    export CLAUDE_CONFIG_DIR=$SANDBOX/ba/claude INTAKE=$SANDBOX/ba/intake RAN=$SANDBOX/ba/ran
    local dir=$CLAUDE_CONFIG_DIR/skills/mac-activity/scripts out new=$(date -u +%Y%m%dT%H%M%SZ) old=$(date -u -v-8d +%Y%m%dT%H%M%SZ)
    local biome=$'stream\tside\tfiles\ttombstone_files\trecords\tfirst_utc\tlast_utc
Other\tlocal\t1\t0\t1\t2001-01-01T00:00:00+00:00\t2030-01-01T00:00:00+00:00
App.InFocus\tlocal\t1\t0\t2\t2026-11-29T10:00:00+00:00\t2026-12-27T00:28:17+00:00
App.InFocus\tremote\t1\t0\t2\t2026-11-28T10:00:00+00:00\t2026-12-26T00:28:17+00:00
App.WebUsage\tlocal\t1\t0\t0\tNone\tNone'
    local browsers=$'browser\tprofile\tvisits\tfirst_utc\tlast_utc\tpath
brave\tDefault\t2\t2026-09-28T10:00:00+00:00\t2026-12-26T00:28:17+00:00\tx/History
safari\tdefault\t0\tNone\tNone\tx/History.db'
    # copy <part> <name> <manifest>: a finished copy
    copy() {
        mkdir -p "$INTAKE/$1/$2"
        print -r -- "$3" > "$INTAKE/$1/$2/manifest.tsv"
        print -r -- "0  manifest.tsv" > "$INTAKE/$1/$2/SHA256SUMS"
    }
    mkdir -p "$INTAKE" "$dir"
    : > "$RAN"
    out=$(biome-archive 2>&1) && { print "no scripts, yet it succeeded"; exit 1; }
    has "$out" "biome-archive: no $dir/snapshot-biome.sh"
    # the stand-ins make a copy named MADE from the manifest beside them
    local part script
    for part script in biome snapshot-biome.sh browsers snapshot-browsers.py; do
        print -r -- "${(P)part}" > "$SANDBOX/ba/$part.tsv"
        print -r -- '#!/bin/sh
echo '$part' >> "$RAN"
d=$INTAKE/'$part'/MADE; mkdir -p "$d"; cp "$INTAKE/../'$part'.tsv" "$d/manifest.tsv"; echo "$d"; du -sh "$d"/*' > "$dir/$script"
        chmod +x "$dir/$script"
    done
    eq "$(biome-archive -n)" "biome: would be copied; browsers: would be copied" "dry run"
    eq "$(<$RAN)$(print -r -- "$INTAKE"/*(N))" "" "a dry run copies nothing"
    out=$(biome-archive) || { print -r -- "$out"; exit 1; }
    has "${out##*$'\n'}" "biome: saved $INTAKE/biome/MADE ("
    has "${out##*$'\n'}" "), 2026-11-28 to 2026-12-27; browsers: saved $INTAKE/browsers/MADE ("
    has "${out##*$'\n'}" "), 2026-09-28 to 2026-12-26; run again by 2027-01-17"
    # both fresh: nothing runs; --force runs both
    copy biome $new "$biome"
    copy browsers $new "$browsers"
    : > "$RAN"
    out=$(biome-archive) || { print -r -- "$out"; exit 1; }
    has "$out" "biome: nothing copied, the copy of $(date +%F) (2026-11-28 to 2026-12-27) is under 7 days old; browsers: nothing copied"
    has "$out" "; run again by 2027-01-17"
    eq "$(<$RAN)" "" "fresh: nothing runs"
    biome-archive --force > /dev/null
    eq "$(<$RAN)" $'biome\nbrowsers' "--force runs both"
    # each by its own date: an old one, one without its sums, one short of a file, one from the future
    : > "$RAN"
    mv "$INTAKE/browsers/$new" "$INTAKE/browsers/$old"
    out=$(biome-archive)
    eq "$(<$RAN)" browsers "only the old part"
    has "$out" "biome: nothing copied"
    has "$out" "browsers: saved"
    copy browsers $new "$browsers"
    : > "$RAN"
    /bin/rm -f "$INTAKE/biome/$new/SHA256SUMS"
    biome-archive > /dev/null
    print -r -- "0  gone.tgz" > "$INTAKE/biome/$new/SHA256SUMS"
    biome-archive > /dev/null
    mv "$INTAKE/biome/$new" "$INTAKE/biome/20990101T000000Z"
    copy biome 20990101T000000Z "$biome"
    biome-archive > /dev/null
    eq "$(<$RAN)" $'biome\nbiome\nbiome' "an unfinished or future copy does not count"
    # one part failing leaves the other alone and fails the run
    print -r -- $'#!/bin/sh\necho "cannot copy edge Default" >&2; exit 1' > "$dir/snapshot-browsers.py"
    out=$(biome-archive --force 2>&1) && { print "a failed part, yet it succeeded"; exit 1; }
    has "$out" "cannot copy edge Default"
    has "${out##*$'\n'}" "biome: saved"
    has "${out##*$'\n'}" "browsers: FAILED, nothing copied; run again by 2027-01-17"
    print -r -- "${biome%%$'\n'*}" > "$SANDBOX/ba/biome.tsv"
    out=$(biome-archive --force 2>&1) && { print "an empty copy, yet it succeeded"; exit 1; }
    has "$out" "biome-archive: no dated records in"
}

# logbook_env: logbook-backup on an invented database in its own backup folder, as $src and
# $dst; zstd is a gzip stand-in, so the test does not depend on what is installed
logbook_env() {
    mac_only
    load_one logbook-backup.sh
    ((${+functions[logbook-backup]})) || exit 77 # sqlite3 or tar missing
    _BACKUP_ROOT=$SANDBOX/$1/backup
    src=$SANDBOX/$1/data dst=$_BACKUP_ROOT/logbook calls=$SANDBOX/$1/calls
    mkdir -p "$src/files" "$dst" "$SANDBOX/$1/bin" "$SANDBOX/$1/tmp"
    print -r -- $'#!/bin/sh\ncase "$*" in *-t*) shift 2; exec gzip -t < "$1" ;; esac\nexec gzip -c' > "$SANDBOX/$1/bin/zstd"
    chmod +x "$SANDBOX/$1/bin/zstd"
    path=("$SANDBOX/$1/bin" $path)
    export LOGBOOK_DATA=$src TMPDIR=$SANDBOX/$1/tmp
    ssh() { print -r -- "${@[${@[(i)status-put]},-1]} <$(cat)>" >> "$calls"; return 1; }
    sqlite3 "$src/logbook.db" 'pragma journal_mode = wal; create table t (x); insert into t values (1);
        create table entries (x); insert into entries values (1); create table things (x); insert into things values (1);
        create table files (x); insert into files values (1);' > /dev/null
    sqlite3 "$src/corpus.db" 'create table c (x);'
    print f > "$src/files/f"
    touch -t 202601010000 "$src"/*.db "$src/files/f" "$src/files"
}

# Writes only what changed, reports every real run, leaves nothing in the temp dir
test_logbook_backup() {
    local src dst calls out d
    logbook_env lb
    out=$(logbook-backup -n) || { print -r -- "$out"; exit 1; }
    eq "$(print -r -- "$dst"/*(DN:t))$(cat "$calls" 2> /dev/null)" "" "a dry run writes and reports nothing"
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    local -a dbs=("$dst"/logbook-2*.tar.zst(N)) tgz=("$dst"/logbook-files-*.tgz(N))
    eq "${#dbs} ${#tgz} $(print -rl -- "$dst"/*(DN) | wc -l | tr -d ' ')" "1 1 2" "one archive of each, nothing else"
    eq "$(/usr/bin/stat -f %Lp $dbs $tgz | paste -sd' ' -)" "600 600" "private"
    has "$(<$calls)" "status-put mac logbook-backup ok 2073600 - <${dbs[1]:t} "
    d=$SANDBOX/lb/restored
    mkdir "$d" && tar -xf "$dbs[1]" -C "$d"
    eq "$(print -r -- "$d"/*(:t))" "corpus.db logbook.db" "every db is in it, no -wal or -shm"
    eq "$(sqlite3 "$d/logbook.db" 'select x from t')" 1 "restored row"
    # unchanged, then opened without a write (an empty WAL): nothing written, still reported
    : > "$calls"
    : > "$src/logbook.db-wal"
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    has "$out" "db     : unchanged since ${dbs[1]:t}"
    has "$out" "files  : unchanged since ${tgz[1]:t}"
    eq "$(print -rl -- "$dst"/*(DN) | wc -l | tr -d ' ')" 2 "nothing written"
    has "$(<$calls)" "status-put mac logbook-backup ok 2073600 - <${dbs[1]:t} "
    # a write that is still only in the WAL counts; the attachments stay as they are
    sleep 1.1 # the archive names have one-second steps
    print x > "$src/logbook.db-wal"
    has "$(logbook-backup -n)" "→ $dst/logbook-2"
    /bin/rm -f "$src/logbook.db-wal"
    sqlite3 "$src/logbook.db" 'insert into t values (2);'
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    dbs=("$dst"/logbook-2*.tar.zst) tgz=("$dst"/logbook-files-*.tgz)
    eq "${#dbs} ${#tgz}" "2 1" "a new db archive only"
    # a db restored with its old mtime counts, a foreign archive name does not
    sleep 1.1
    : > "$dst/logbook-20991105-033000.tar.zst"
    sqlite3 "$src/history.db" 'create table h (x);' && touch -t 202601010000 "$src/history.db"
    has "$(logbook-backup -n)" "→ $dst/logbook-2"
    /bin/rm -f "$src/history.db" "$dst/logbook-20991105-033000.tar.zst"
    # so does an attachments archive from before the times: nothing is written again
    mv "$tgz[1]" "$dst/logbook-files-2026-01-02.tgz"
    has "$(logbook-backup -n)" "files  : unchanged since logbook-files-2026-01-02.tgz"
    mv "$dst/logbook-files-2026-01-02.tgz" "$tgz[1]"
    # --keep with nothing new renames the newest of each; the next run still knows them
    out=$(logbook-backup --keep) || { print -r -- "$out"; exit 1; }
    eq "$(print -r -- "$dst"/keep-*(:t))" "keep-${dbs[2]:t} keep-${tgz[1]:t}" "kept"
    has "$(logbook-backup)" "db     : unchanged since keep-${dbs[2]:t}"
    eq "$(print -r -- "$TMPDIR"/*(DN))" "" "the temp dir is empty again"
}

# A process that never stops writing does not hold the backup up: the copy is one snapshot
test_logbook_backup_busy() {
    local src dst calls out busy=$SANDBOX/lbw/busy
    logbook_env lbw
    sqlite3 "$src/logbook.db" 'create table big (x); with recursive r (i) as (select 1 union all select i + 1 from r where i < 20000)
        insert into big select zeroblob(4000) from r;'
    touch "$busy"
    {
        repeat 800; do # 8 s at most
            [[ -e $busy ]] || break
            print 'update t set x = x + 1;'
            sleep 0.01
        done | sqlite3 "$src/logbook.db"
        /bin/rm -f "$busy"
    } &
    sleep 0.3
    out=$(logbook-backup 2>&1) || { print -r -- "$out"; exit 1; }
    [[ -e $busy ]] || { print "the backup only ended after the writer did"; exit 1; }
    /bin/rm -f "$busy"
    wait
}

# Every failure returns 1, is reported, and leaves the archives alone
test_logbook_backup_fails() {
    local src dst calls out before
    logbook_env lbf
    print old > "$dst/logbook-2025-01-01-033000.tar.zst"
    touch -t 202501010330 "$dst/logbook-2025-01-01-033000.tar.zst"
    before=$(print -r -- "$dst"/*(DN:t))
    fails() {
        : > "$calls"
        "${@[2,-1]}" > "$SANDBOX/lbf/out" 2>&1 && { print "$1, yet logbook-backup succeeded"; exit 1; }
        eq "$(<$calls)" "status-put mac logbook-backup fail 2073600 - <exit 1>" "$1: reported"
        eq "$(print -r -- "$dst"/*(DN:t))" "$before" "$1: archives untouched"
        eq "$(print -r -- "$TMPDIR"/*(DN))" "" "$1: temp dir empty"
    }
    LOGBOOK_DATA=$SANDBOX/no-logbook DEV=$SANDBOX/no-dev fails "no db" logbook-backup
    PATH=/usr/bin:/bin:/usr/sbin:/sbin fails "no zstd" logbook-backup
    has "$(<$SANDBOX/lbf/out)" "run: re"
    find() { command find "$@"; [[ $* != *-newer* ]]; }
    fails "unreadable data folder" logbook-backup
    unfunction find
    local old=$dst/logbook-2025-01-01-033000.tar.zst late
    touch -t 203001010000 "$old"
    fails "an archive with a future mtime" logbook-backup
    has "$(<$SANDBOX/lbf/out)" "${old:t} is dated in the future"
    touch -t 202501010330 "$old"
    for late in logbook-2099-01-01-033000.tar.zst logbook-files-2099-01-01-033000.tgz; do
        touch -t 202501010330 "$dst/$late"
        before=$(print -r -- "$dst"/*(DN:t))
        fails "a future name" logbook-backup
        has "$(<$SANDBOX/lbf/out)" "$late is dated in the future"
        /bin/rm -f "$dst/$late"
    done
    before=${old:t}
    sqlite3 "$src/logbook.db" 'delete from entries;'
    fails "no entries" logbook-backup
    has "$(<$SANDBOX/lbf/out)" "logbook.db has no entries or no things"
    sqlite3 "$src/logbook.db" 'insert into entries values (1);'
    head -c 100000 /dev/urandom > "$old" # the last archive was far bigger
    touch -t 202501010330 "$old"
    fails "a shrunken db" logbook-backup
    has "$(<$SANDBOX/lbf/out)" "less than half of ${old:t}"
    mv "$_BACKUP_ROOT" "$_BACKUP_ROOT.away"
    before=
    fails "no backup folder" logbook-backup
    [[ -e $_BACKUP_ROOT ]] && { print "the backup folder was made locally"; exit 1; }
    mv "$_BACKUP_ROOT.away" "$_BACKUP_ROOT"
    before=${old:t}
    print 'not a database, only text that is long enough' > "$src/corpus.db"
    fails "a broken db" logbook-backup
}

# --accept-smaller takes an emptied or shrunken database on purpose
test_logbook_backup_smaller() {
    local src dst calls out
    logbook_env lbs
    head -c 100000 /dev/urandom > "$dst/logbook-2025-01-01-033000.tar.zst"
    touch -t 202501010330 "$dst/logbook-2025-01-01-033000.tar.zst"
    /bin/rm -f "$src/logbook.db"
    : > "$src/logbook.db" # emptied: passes quick_check
    logbook-backup > /dev/null 2>&1 && { print "an emptied db was archived"; exit 1; }
    out=$(logbook-backup --accept-smaller) || { print -r -- "$out"; exit 1; }
    has "$out" "done   : logbook-2"
    has "$(logbook-backup)" "db     : unchanged since"
}

# Lost attachments never push the good archive out, however much sources/ holds; one --accept-smaller
# settles it for every later run, also when nothing at all is left to archive
test_logbook_backup_files_lost() {
    local src dst calls out good n lost
    logbook_env lbl
    fails() {
        : > "$calls"
        logbook-backup > "$SANDBOX/lbl/out" 2>&1 && { print "$1, yet logbook-backup succeeded"; exit 1; }
        has "$(<$SANDBOX/lbl/out)" "$2"
        eq "$(<$calls)" "status-put mac logbook-backup fail 2073600 - <exit 1>" "$1: reported"
        eq "$(print -r -- "$dst"/*files-*(:t))" "$good" "$1: the good archive is the only one"
    }
    passes() {
        out=$(logbook-backup "${@[2,-1]}" 2>&1) || { print -r -- "$1: $out"; exit 1; }
        eq "$(print -r -- "$TMPDIR"/*(DN))" "" "$1: temp dir empty"
        sleep 1.1 # the archive names have one-second steps
    }
    mkdir "$src/sources" "$src/files/ab"
    for n in {1..9}; do head -c 6000 /dev/urandom > "$src/files/ab/$n"; done # 54 kB beside f
    head -c 120000 /dev/urandom > "$src/sources/export"
    sqlite3 "$src/logbook.db" "insert into files select value from json_each('[2,3,4,5,6,7,8,9,10]')"
    passes "all there"
    good=$(print -r -- "$dst"/logbook-files-*(:t))
    eq "$(tar -tzf "$dst/$good" | grep -c '^files/.*[^/]$')" 10 "the attachments are under files/"
    # emptied, the folder still there; the new archive would be two thirds of the good one
    mv "$src/files/ab" "$SANDBOX/lbl/ab"
    sleep 1.1
    sqlite3 "$src/logbook.db" 'insert into t values (2);'
    fails "emptied attachments" "files holds 1 of the 10 attachments in the database"
    eq "$(print -rl -- "$dst"/logbook-2*(N) | wc -l | tr -d ' ')" 2 "the db is archived all the same"
    # gone, with sources/ as it was
    mv "$src/files" "$SANDBOX/lbl/files"
    fails "missing attachments" "files holds 0 of the 10"
    has "$(logbook-backup -n 2>&1)" "files holds 0 of the 10"
    # moved: $LOGBOOK_FILES is counted and archived in its place; an unmounted one is a loss
    mv "$SANDBOX/lbl/ab" "$SANDBOX/lbl/files/ab"
    mv "$SANDBOX/lbl/files" "$SANDBOX/lbl/store"
    LOGBOOK_FILES=$SANDBOX/lbl/away fails "an unmounted store" "away holds 0 of the 10"
    touch "$SANDBOX/lbl/store/f"
    LOGBOOK_FILES=$SANDBOX/lbl/store passes "a moved store"
    lost=$(print -r -- "$dst"/logbook-files-*(:t))
    [[ $lost != "$good" ]] || { print "a moved store was not archived"; exit 1; }
    mkdir "$SANDBOX/lbl/restored" && tar -xf "$dst/$lost" -C "$SANDBOX/lbl/restored"
    eq "$(cd "$SANDBOX/lbl/restored" && print -r -- *) $(diff -r "$SANDBOX/lbl/store" "$SANDBOX/lbl/restored/files")" "files sources " "restored as files/ + sources/"
    # accepted once: archived, and no later run fails, changed or not
    passes "accepted" --accept-smaller
    has "$out" "done   : logbook-files-2"
    passes "after it"
    has "$out" "files  : unchanged since"
    print x > "$src/sources/more"
    passes "after it, with a change"
    has "$out" "done   : logbook-files-2"
    # nothing at all left: the same
    mv "$src/sources" "$SANDBOX/lbl/sources"
    passes "nothing left" --accept-smaller
    passes "after nothing left"
    # attachments the database lists no more are no loss
    mv "$SANDBOX/lbl/sources" "$src/sources"
    mkdir "$src/files" && print f > "$src/files/f"
    sqlite3 "$src/logbook.db" 'delete from files where x > 1;'
    passes "no rows, no alarm"
}

# sources/ that shrinks is caught by the size; accepted once, the next run passes
test_logbook_backup_sources_lost() {
    local src dst calls out
    logbook_env lbq
    mkdir "$src/sources"
    head -c 100000 /dev/urandom > "$src/sources/export"
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    sleep 1.1
    /bin/rm -f "$src/sources/export"
    out=$(logbook-backup 2>&1) && { print "emptied sources were archived"; exit 1; }
    has "$out" "less than half of logbook-files-2"
    out=$(logbook-backup --accept-smaller) || { print -r -- "$out"; exit 1; }
    sleep 1.1
    print x > "$src/sources/more"
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    has "$out" "done   : logbook-files-2"
}

# 3 newest, then the last one of 2 earlier weeks; other names are never touched
test_logbook_prune() {
    local src dst calls out d
    logbook_env lbp
    # a Saturday back to a Monday four weeks earlier, two of them on one day
    for d in 12-26-033000 12-25-220000 12-25-033000 12-24-033000 12-21-033000 12-20-033000 12-19-033000 \
        12-13-033000 12-12-033000 12-01-033000; do
        print x > "$dst/logbook-2026-$d.tar.zst"
        print x > "$dst/logbook-files-2026-$d.tgz"
    done
    local -a others=(files-20261220T153100Z.tgz keep-logbook-2026-01-01-033000.tar.zst logbook-2026-12-23.db logbook-2026-12-25.db
        logbook-20261220T153100Z.db logbook-files-2026-12-23.tgz logbook-files-2026-12-25.tgz)
    for d in $others; do print x > "$dst/$d"; done
    touch "$dst"/* # newer than the data: nothing to copy, only to prune
    out=$(logbook-backup) || { print -r -- "$out"; exit 1; }
    eq "$(print -rl -- "$dst"/logbook-2026-12-??-*(:t) | paste -sd' ' -)" \
        "logbook-2026-12-13-033000.tar.zst logbook-2026-12-20-033000.tar.zst logbook-2026-12-25-033000.tar.zst logbook-2026-12-25-220000.tar.zst logbook-2026-12-26-033000.tar.zst" "db archives"
    eq "$(print -r -- "$dst"/logbook-files-2026-12-??-*(:t))" \
        "logbook-files-2026-12-20-033000.tgz logbook-files-2026-12-26-033000.tgz" "file archives"
    for d in $others; do [[ -f $dst/$d ]] || { print "pruned $d"; exit 1; }; done
    has "$out" "pruned : logbook-2026-12-24-033000.tar.zst"
}

# With no Anki backup anywhere, neither command picks a file from the cwd
test_anki_no_backup() {
    mac_only
    load_one anki-backup.sh
    load_one anki-restore.sh
    ((${+functions[anki-backup]} && ${+functions[anki-restore]})) || exit 77
    _ANKI_PROFILE=$SANDBOX/no-backup/profile _BACKUP_ROOT=$SANDBOX/no-backup/root # test_backup_prune made some
    mkdir -p "$SANDBOX/cwd" "$_ANKI_PROFILE/collection.media" && cd "$SANDBOX/cwd" || exit 1
    print x > stray.colpkg
    print m > "$_ANKI_PROFILE/collection.media/m.mp3"
    local err
    err=$(anki-backup 2>&1 > /dev/null)
    eq "$?" 1 "anki-backup status"
    has "$err" "no backups/*.colpkg"
    eq "$(print -r -- "$_BACKUP_ROOT"/anki/*(N:t))" "" "nothing copied"
    err=$(anki-restore 2>&1 > /dev/null)
    eq "$?" 1 "anki-restore status"
    has "$err" "no backup found"
}

# ── doctor ───────────────────────────────────────────────────────────────────

test_doctor_bad() {
    jq() { :; } # the one REQUIRED_TOOLS name
    load_one doctor.sh
    local _issues=4 out
    out=$(plain "$(_doctor_bad "thing broke" "fix: a" "fix: b"; print "n=$_issues")")
    eq "$out" "  ✗ thing broke
    → fix: a
    → fix: b
n=5" "_doctor_bad output and count"
    _doctor_bad "x" > /dev/null
    eq "$_issues" 5 "_issues after one call"
}

# Which checks doctor runs on each machine, by section, in print order
# (the table in .claude/architecture-doctor-sections.md)
test_doctor_plan() {
    jq() { :; }
    load_one doctor.sh
    local -A want=(
        "MAC PERSONAL" "hm hm_repo q|hm hm_applied q|accounts claude q|accounts gh -|accounts key q|accounts github_ssh -|accounts github_signing -|accounts wakatime q|accounts apps q|server hetzner -|machine shortcuts q|machine alfred q|machine touchid q|machine disk q|machine jobs q|machine backups q|machine reboot q|machine audit_age q|audit pushurl -"
        "MAC WORK" "hm hm_repo q|hm hm_applied q|accounts claude q|accounts gh -|accounts key q|accounts github_ssh -|accounts github_signing -|accounts wakatime q|accounts apps q|machine shortcuts q|machine alfred q|machine touchid q|machine disk q|machine jobs q|machine reboot q|machine audit_age q|audit pushurl -"
        "LINUX PERSONAL" "hm hm_repo q|hm hm_applied q|accounts gh -|accounts key q|accounts github_ssh -|accounts github_signing -|accounts wakatime q|machine disk q|machine reboot q"
        "LINUX SERVER" "hm hm_repo q|hm hm_applied q|accounts key q|server server q"
    )
    local machine
    for machine in "${(@k)want}"; do
        eq "$(HM_TAG=${machine% *} HM_PROFILE=${machine#* } _doctor_plan | paste -sd'|' -)" "${want[$machine]}" "$machine"
    done
}

# doctor calls each planned check once, in plan order, under a header per section
test_doctor_sections() {
    jq() { :; }
    load_one doctor.sh
    _doctor_plan() { print "hm a q\nhm b q\nmachine c q\naudit d -"; }
    _doctor_d() { _doctor_bad "d"; }
    _doctor_a() { _done "a"; }
    _doctor_b() { _doctor_bad "b"; }
    _doctor_c() { _done "c"; }
    local out
    out=$(plain "$(doctor)")
    eq "$out" "
━━━ hm doctor (PERSONAL)

── hm
  ● a
  ✗ b

── this machine
  ● c

  ✗ 1 issue(s) need attention" "sectioned output"
}

# _doctor_server_report <label> <probe output>: what it prints, what it counts
server_report() {
    local _issues=0
    _doctor_server_report hz "$1" > "$SANDBOX/report"
    plain "$(<$SANDBOX/report)"
    print "n=$_issues"
}

test_doctor_server_report() {
    jq() { :; }
    load_one doctor.sh
    local out
    out=$(server_report $'ok\nctrs 2\ndisk 32')
    eq "$out" $'  ● hz health (no failed units, 2 container(s) up, disk 32%)\nn=0' "all good"
    out=$(server_report $'ok\nunit caddy.service\nctrs 1\ndisk 32')
    has "$out" "✗ hz health (1 container(s) up, disk 32%)"
    has "$out" "→ failed unit: caddy.service"
    has "$out" "n=1"
    out=$(server_report $'ok\nctr web (Up 2 hours (unhealthy))\nctrs 2\ndisk 32')
    has "$out" "→ container: web (Up 2 hours (unhealthy))"
    has "$out" "n=1"
    out=$(server_report $'ok\nctrs 2\ndisk 85')
    has "$out" "→ root disk 85% used (flag at 85%)"
    has "$out" "n=1"
    out=$(server_report $'ok\nunit ?\nctr ?\ndisk 32')
    has "$out" "● hz health (disk 32%)"
    has "$out" "▲ hz health: can't tell systemd docker"
    has "$out" "n=0"
    out=$(server_report $'ok\nctrs 2\ndisk 32\nreboot\nrpkg linux-base\nrpkg systemd')
    has "$out" "● hz health (no failed units, 2 container(s) up, disk 32%)"
    has "$out" "▲ hz: reboot pending (linux-base, systemd)"
    has "$out" "hetzner-reboot.sh"
    has "$out" "n=0"
    out=$(server_report '')
    eq "$out" $'  ▲ hz health: can\'t tell (the probe gave no answer)\nn=0' "no ok line"
    local base=$'ok\nctrs 2\ndisk 32'
    out=$(server_report "$base"$'\nflag fail hetzner.disk: 91% used\nflag warn mac.backup: stale: no report for 36d (last: ok x)')
    has "$out" "✗ hz status: 2 check(s) not ok"
    has "$out" $'    → fail hetzner.disk: 91% used\n    → warn mac.backup: stale: no report for 36d (last: ok x)'
    has "$out" "n=1"
    out=$(server_report "$base"$'\nflag warn mac.mac-activity: biome: PULL NOW')
    has "$out" $'  ▲ hz status: 1 check(s) not ok\n    → warn mac.mac-activity: biome: PULL NOW'
    has "$out" "n=0"
    out=$(server_report "$base"$'\nflag fail status: no checks in /home/deploy/status')
    has "$out" "✗ hz status: 1 check(s) not ok"
    has "$out" "n=1"
}

# The probe passes on status-get --flags, found on PATH or in ~/.local/bin; none installed: no flag line
test_doctor_server_probe_flags() {
    jq() { :; }
    load_one doctor.sh
    ((${+commands[timeout]})) || exit 77 # the probe's timeout (coreutils), always on the server
    local bin=$SANDBOX/probe-bin out
    mkdir -p "$bin" "$HOME/.local/bin"
    [[ -z $(PATH=$bin:$PATH command -v status-get) ]] || exit 77 # this machine has a real one
    out=$(_doctor_server_probe | PATH=$bin:$PATH sh -s 2> /dev/null)
    eq "${(F)${(@M)${(@f)out}:#flag *}}" "" "no status-get: no flag line"
    print '#!/bin/sh\n[ "$1" = --flags ] && printf "warn a.b: one\\nfail c.d: two\\n"' > "$bin/status-get"
    chmod +x "$bin/status-get"
    out=$(_doctor_server_probe | PATH=$bin:$PATH sh -s 2> /dev/null)
    eq "${(F)${(@M)${(@f)out}:#flag *}}" $'flag warn a.b: one\nflag fail c.d: two' "status-get on PATH"
    command mv "$bin/status-get" "$HOME/.local/bin/status-get"
    out=$(_doctor_server_probe | PATH=$bin:$PATH sh -s 2> /dev/null)
    eq "${(F)${(@M)${(@f)out}:#flag *}}" $'flag warn a.b: one\nflag fail c.d: two' "status-get in ~/.local/bin only"
}

test_doctor_reboot() {
    jq() { :; }
    load_one doctor.sh
    local now=$(date +%s)
    softwareupdate() {
        print 'Software Update found the following new or updated software:'
        print '* Label: macOS 27.4-27E50'
        print '\tTitle: macOS 27.4, Version: 27.4, Size: 9G, Recommended: YES, Action: restart,'
        print '* Label: Safari'
        print '\tTitle: Safari 27.4, Version: 27.4, Size: 200M, Recommended: YES,'
    }
    sysctl() { print "{ sec = $((now - 3600)), usec = 5 } Tue Dec 22 10:14:01 2026"; }
    eq "$(plain "$(_doctor_reboot)")" "  ▲ macOS update waiting for a restart: macOS 27.4" "update pending"
    softwareupdate() { print 'No new software available.'; }
    sysctl() { print "{ sec = $((now - 20 * 86400)), usec = 5 } Tue Dec 2 10:14:01 2026"; }
    eq "$(plain "$(_doctor_reboot)")" "  ▲ up 20 days, restart when convenient" "20 days up"
    sysctl() { print "{ sec = $((now - 3600)), usec = 5 } Tue Dec 22 10:14:01 2026"; }
    eq "$(_doctor_reboot)" "" "neither"
}

# git as a throwaway identity (the sandbox has no git config)
g() { git -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }

# hm_repo <name>: $SANDBOX/<name>/repo with one pushed commit, origin a bare repo beside it
hm_repo() {
    local d=$SANDBOX/$1
    mkdir -p "$d"
    git init -q --bare "$d/origin.git"
    g clone -q "$d/origin.git" "$d/repo" 2> /dev/null
    print a > "$d/repo/a"
    g -C "$d/repo" add a && g -C "$d/repo" commit -qm one && g -C "$d/repo" push -q origin HEAD 2> /dev/null
}

# hm_doc <fn> <args>…: run a doctor part, print its plain output and the count
hm_doc() {
    local _issues=0
    "$@" > "$SANDBOX/hm.out"
    plain "$(<$SANDBOX/hm.out)"
    print "n=$_issues"
}

test_doctor_hm_repo() {
    jq() { :; }
    load_one doctor.sh
    hm_repo hmr
    local r=$SANDBOX/hmr/repo out
    has "$(hm_doc _doctor_hm_repo $r)" "● hm repo (clean, pushed, up to date)"
    print b >> $r/a
    out=$(hm_doc _doctor_hm_repo $r)
    has "$out" "✗ hm repo: 1 uncommitted"
    has "$out" "flakes only see tracked files"
    has "$out" "n=1"
    g -C $r checkout -q a
    print n > $r/new
    has "$(hm_doc _doctor_hm_repo $r)" "✗ hm repo: 1 untracked"
    /bin/rm $r/new
    g -C $r commit -qm two --allow-empty
    out=$(hm_doc _doctor_hm_repo $r)
    has "$out" "✗ hm repo: 1 not pushed"
    has "$out" 'git -C $HM push'
    g -C $r push -q origin HEAD 2> /dev/null
    g clone -q "$SANDBOX/hmr/origin.git" "$SANDBOX/hmr/other" 2> /dev/null
    g -C "$SANDBOX/hmr/other" commit -qm three --allow-empty
    g -C "$SANDBOX/hmr/other" push -q origin HEAD 2> /dev/null
    out=$(HM_TAG=LINUX hm_doc _doctor_hm_repo $r)
    has "$out" "✗ hm repo: 1 behind"
    has "$out" "run: hmpll, then re"
    g -C $r branch -q --unset-upstream
    out=$(hm_doc _doctor_hm_repo $r)
    has "$out" "▲ hm repo: can't tell (no upstream branch)"
    has "$out" "n=0"
}

# A failed fetch never reads as plain "up to date"
test_doctor_hm_repo_offline() {
    jq() { :; }
    load_one doctor.sh
    hm_repo hmo
    mv "$SANDBOX/hmo/origin.git" "$SANDBOX/hmo/gone.git"
    has "$(hm_doc _doctor_hm_repo $SANDBOX/hmo/repo)" "● hm repo (clean, pushed, up to date as of the last fetch)"
}

# nix stub: outPath per attr from $SANDBOX/nix.<home|darwin>, each call logged
hm_nix() {
    nix() {
        print -r -- "$*" >> "$SANDBOX/nix.calls"
        local a=${@[-1]}
        [[ -e $SANDBOX/nix.fail ]] && { print -u2 "warning: dirty"; print -u2 "error: flake input missing"; return 1; }
        [[ $a == *homeConfigurations* ]] && print -rn -- "$(<$SANDBOX/nix.home)" || print -rn -- "$(<$SANDBOX/nix.darwin)"
    }
}

test_doctor_hm_applied() {
    mac_only # the commit list reads the link mtime with BSD stat
    jq() { :; }
    load_one doctor.sh
    hm_repo hma
    hm_nix
    local r=$SANDBOX/hma/repo link=$SANDBOX/hma/current-home sys=$SANDBOX/hma/system out
    ln -s /nix/store/aaa-home $link
    touch -h -t 202001010000 $link
    ln -s system-1-link $sys
    touch -h -t 203001010000 $sys # in the future: no system hint here
    print -n /nix/store/aaa-home > $SANDBOX/nix.home
    print -n /nix/store/ddd-home > $SANDBOX/nix.darwin
    HM_NAME=MAC
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "● hm applied (generation matches the repo)"
    has "$out" "n=0"
    has "$(<$SANDBOX/nix.calls)" "eval --offline --raw $r#homeConfigurations.mac.activationPackage.outPath"
    : > $SANDBOX/nix.calls
    hm_doc _doctor_hm_applied $r $link /nonexistent $sys > /dev/null
    eq "$(<$SANDBOX/nix.calls)" "" "cached: no second eval"
    g -C $r commit -qm two --allow-empty
    hm_doc _doctor_hm_applied $r $link /nonexistent $sys > /dev/null
    has "$(<$SANDBOX/nix.calls)" "homeConfigurations.mac"
    : > $SANDBOX/nix.calls
    print -n /nix/store/bbb-home > $SANDBOX/nix.home
    print -n /nix/store/aaa-home > $SANDBOX/nix.darwin
    print c >> $r/a # a working-tree change is a new cache key
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "● hm applied (applied by sure)"
    has "$(<$SANDBOX/nix.calls)" "darwinConfigurations.mac.config.home-manager.users.$USER.home.activationPackage.outPath"
    g -C $r checkout -q a
    print -n /nix/store/ddd-home > $SANDBOX/nix.darwin
    g -C $r commit -qm three --allow-empty
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "✗ hm not applied: a rebuild would change this machine"
    has "$out" "→ run: re"
    has "$out" " three"
    has "$out" " one"
    has "$out" "n=1"
    out=$(HM_TAG=LINUX hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "✗ hm not applied"
    : > $SANDBOX/nix.fail
    g -C $r commit -qm four --allow-empty
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "▲ hm applied: can't tell (error: flake input missing)"
    has "$out" "n=0"
    out=$(hm_doc _doctor_hm_applied $r $SANDBOX/hma/none /nonexistent $sys)
    has "$out" "▲ hm applied: can't tell (no generation link"
}

test_doctor_hm_system() {
    mac_only
    jq() { :; }
    load_one doctor.sh
    hm_repo hms
    local r=$SANDBOX/hms/repo sys=$SANDBOX/hms/system out
    ln -s system-1-link $sys
    touch -h -t 202001010000 $sys
    mkdir -p $r/functions
    print d > $r/darwin.nix && g -C $r add darwin.nix && g -C $r commit -qm "touch darwin"
    print x > $r/functions/x && g -C $r add functions/x && g -C $r commit -qm "touch functions"
    out=$(hm_doc _doctor_hm_system $r $sys)
    has "$out" "▲ 1 commit(s) since the last sure (2020-01-01) touch the system half"
    has "$out" " touch darwin"
    [[ $out == *"touch functions"* ]] && { print "functions/x listed"; exit 1; }
    has "$out" "→ run: sure"
    has "$out" "n=0"
}

# After a sure, a commit that only touches the system half still gets its hint
test_doctor_hm_sure_hint() {
    mac_only
    jq() { :; }
    load_one doctor.sh
    hm_repo hmh
    /bin/rm -f $SANDBOX/nix.fail # left behind by test_doctor_hm_applied
    hm_nix
    local r=$SANDBOX/hmh/repo link=$SANDBOX/hmh/current-home sys=$SANDBOX/hmh/system out
    ln -s /nix/store/ddd-home $link
    ln -s system-1-link $sys
    touch -h -t 202001010000 $sys
    print -n /nix/store/hhh-home > $SANDBOX/nix.home
    print -n /nix/store/ddd-home > $SANDBOX/nix.darwin
    print d > $r/darwin.nix && g -C $r add darwin.nix && g -C $r commit -qm "add a cask"
    HM_NAME=MAC
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "● hm applied (applied by sure)"
    has "$out" "▲ 1 commit(s) since the last sure (2020-01-01) touch the system half"
    has "$out" "n=0"
}

# Over ssh with the keychain locked, the three keychain-backed checks can't tell (▲)
test_doctor_locked() {
    jq() { :; }
    load_one doctor.sh
    claude() { :; }
    security() { return 36; }
    gh() { return 1; }
    ssh() { print "Hi! You've successfully authenticated"; }
    print "ssh-ed25519 AAAA t" > $SANDBOX/k.pub
    _doctor_key_path() { print -rn -- $SANDBOX/k.pub; }
    locked_run() {
        local _issues=0
        { _doctor_claude; _doctor_gh; _doctor_github_ssh; _doctor_github_signing; } > "$SANDBOX/locked.out"
        plain "$(<$SANDBOX/locked.out)"
        print "n=$_issues"
    }
    local out
    out=$(SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" locked_run)
    has "$out" "▲ Claude Code login: can't tell (keychain locked over ssh)"
    has "$out" "▲ gh login: can't tell (keychain locked over ssh)"
    has "$out" "▲ GitHub signing key registration: can't tell (keychain locked over ssh)"
    has "$out" "n=0"
    unset SSH_CONNECTION
    out=$(locked_run)
    has "$out" "✗ Claude Code login"
    has "$out" "✗ gh: no github.com login"
    has "$out" "✗ GitHub signing key registration"
    has "$out" "n=3"
}

# A network check past its time limit can't tell (▲), never counts
test_doctor_timeout() {
    jq() { :; }
    load_one doctor.sh
    _doctor_within() { return 124; }
    print "ssh-ed25519 AAAA t" > $SANDBOX/k.pub
    _doctor_key_path() { print -rn -- $SANDBOX/k.pub; }
    local _issues=0 out
    { _doctor_gh; _doctor_github_ssh; _doctor_github_signing; _doctor_hetzner; } > "$SANDBOX/timeout.out"
    out=$(plain "$(<$SANDBOX/timeout.out)")
    eq "$out" "  ▲ gh login: can't tell (no answer in 8s)
  ▲ GitHub SSH auth: can't tell (no answer in 8s)
  ▲ GitHub signing key registration: can't tell (no answer in 8s)
  ▲ hetzner: can't tell (no answer in 15s)" "time-limit lines"
    eq "$_issues" 0 "nothing counted"
}

test_doctor_within() {
    jq() { :; }
    load_one doctor.sh
    _doctor_within 5 false
    eq "$?" 1 "false"
    _doctor_within 5 true
    eq "$?" 0 "true"
    eq "$(print x | _doctor_within 5 cat)" x "stdin passed on"
    three() { print "args:$*"; return 3; }
    eq "$(_doctor_within 5 three a b)" "args:a b" "a function as the command"
    _doctor_within 5 three > /dev/null
    eq "$?" 3 "its status"
    local start=$SECONDS
    _doctor_within 1 sleep 5
    eq "$?" 124 "killed at the limit"
    ((SECONDS - start < 4)) || { print "took $((SECONDS - start)) s"; exit 1; }
    hang() { exec sleep 5; }
    start=$SECONDS
    _doctor_within 1 hang
    eq "$?" 124 "a hanging function"
    ((SECONDS - start < 4)) || { print "hang took $((SECONDS - start)) s"; exit 1; }
    big() { return 255; }
    _doctor_within 5 big
    eq "$?" 1 "255 comes back as 1"
}

# The checks run at once, print in plan order without interleaving, and leave nothing behind
test_doctor_run() {
    jq() { :; }
    load_one doctor.sh
    mkdir -p $SANDBOX/tmp
    _doctor_plan() { print "hm a q\nhm b q\nmachine c q\nmachine d q"; }
    _doctor_a() {
        local i
        for i in {1..50}; do [[ -e $SANDBOX/run.d ]] && break; sleep 0.1; done
        [[ -e $SANDBOX/run.d ]] && _done "a saw d" || _warn "a ran alone"
        _item "a line two"
    }
    _doctor_b() { print "b first"; sleep 0.2; _doctor_bad "b broke"; }
    _doctor_c() { :; }
    _doctor_d() { : > $SANDBOX/run.d; print -u2 "d to stderr"; _done "d"; }
    local out rc
    out=$(TMPDIR=$SANDBOX/tmp doctor)
    rc=$?
    eq "$(plain "$out")" "
━━━ hm doctor (PERSONAL)

── hm
  ● a saw d
    → a line two
b first
  ✗ b broke

── this machine
d to stderr
  ● d

  ✗ 1 issue(s) need attention" "parallel output"
    eq "$rc" 1 "status with an issue"
    eq "$(print -r -- $SANDBOX/tmp/hm-doctor.*(N))" "" "no run directory left"
    _doctor_b() { _done "b"; }
    out=$(TMPDIR=$SANDBOX/tmp doctor)
    eq "$?" 0 "status, all passed"
    has "$(plain "$out")" "● all checks passed"
    # a check whose process dies says so (▲), and the run goes on
    _doctor_c() { sh -c 'kill -9 $PPID'; }
    out=$(TMPDIR=$SANDBOX/tmp doctor)
    has "$(plain "$out")" "▲ c: can't tell (the check did not finish)"
    eq "$(print -r -- $SANDBOX/tmp/hm-doctor.*(N))" "" "no run directory left"
}

# doctor audit: a remote pushurl to a work org is flagged, naming the repo
test_doctor_pushurl() {
    ((${+commands[fd]})) || exit 77
    jq() { :; }
    load_one doctor.sh
    local r=$HOME/Documents/dev/pu out
    mkdir -p $HOME/Documents/dev/pu/node_modules/dep
    git init -q $r
    git init -q $r/node_modules/dep # skipped, as find skipped it
    git -C $r/node_modules/dep config remote.origin.pushurl git@github.com:42pedago/y.git
    out=$(hm_doc _doctor_pushurl)
    has "$out" "● no push URL to a work org"
    has "$out" "n=0"
    git -C $r config remote.origin.pushurl git@github.com:42pedago/x.git
    out=$(hm_doc _doctor_pushurl)
    has "$out" "✗ push URL to a work org (skips the push block)"
    has "$out" "→ $r: git config --unset-all remote.<name>.pushurl"
    has "$out" "n=1"
    out=$(PATH=/nonexistent hm_doc _doctor_pushurl)
    has "$out" "▲ push URLs: can't tell (fd not on PATH)"
}

# Agents of both nix-darwin and home-manager: a failed, unloaded or silent job is a problem
test_doctor_jobs() {
    mac_only # plutil, BSD stat
    load_one doctor.sh
    ((${+functions[doctor]})) || exit 77 # jq missing
    local sys=$SANDBOX/jobs/sys store=$SANDBOX/jobs/store hm=$SANDBOX/jobs/hm log=$SANDBOX/jobs/j.log out code=0
    mkdir -p "$sys" "$store"
    ln -s "$store" "$hm" # home-manager's LaunchAgents is a link into the store
    eq "$(hm_doc _doctor_jobs $sys $hm)" $'\nn=0' "no agents, no line"
    print -r -- '<plist version="1.0"><dict><key>StandardOutPath</key><string>'$log'</string><key>StartCalendarInterval</key><array><dict><key>Hour</key><integer>3</integer></dict></array></dict></plist>' > "$store/com.darrenkuro.j.plist"
    launchctl() { [[ $code == none ]] && return 1; print -r -- $'\tlast exit code = '$code; }
    touch "$log"
    has "$(hm_doc _doctor_jobs $sys $hm)" "● job j (exit 0, log 0m old, every 24h)"
    code=1
    out=$(hm_doc _doctor_jobs $sys $hm)
    has "$out" "✗ job j: last exit 1"
    has "$out" "n=1"
    code=none
    has "$(hm_doc _doctor_jobs $sys $hm)" "✗ job j: not loaded"
    code="(never exited)" # stuck since its first start
    touch -t 202601010000 "$log"
    has "$(hm_doc _doctor_jobs $sys $hm)" "✗ job j: log last written"
    code=0
    has "$(hm_doc _doctor_jobs $SANDBOX/jobs/none $hm)" "✗ job j: log last written"
    # no log at all: a hint at first, a problem once the installed plist is two periods old
    /bin/rm -f "$log"
    local plist=$HOME/Library/LaunchAgents/com.darrenkuro.j.plist
    mkdir -p "${plist:h}" && touch "$plist"
    has "$(hm_doc _doctor_jobs $sys $hm)" "▲ job j: no log yet"
    touch -t 202601010000 "$plist"
    out=$(hm_doc _doctor_jobs $sys $hm)
    has "$out" "✗ job j: never ran, installed "
    has "$out" "n=1"
}

# A month after the last doctor audit (or never), a hint to run it; doctor audit resets it
test_doctor_audit_age() {
    jq() { :; }
    load_one doctor.sh
    local now=$(date +%s) out
    _doctor_mtime() { :; }
    eq "$(plain "$(hm_doc _doctor_audit_age)")" $'  ▲ audit: never run\n    → run: doctor audit\nn=0' "never run"
    _doctor_mtime() { print $((now - 40 * 86400)); }
    eq "$(plain "$(hm_doc _doctor_audit_age)")" $'  ▲ audit: last run 40d ago\n    → run: doctor audit\nn=0' "40 days"
    _doctor_mtime() { print $((now - 5 * 86400)); }
    eq "$(hm_doc _doctor_audit_age)" $'\nn=0' "5 days: nothing"
    _doctor_pushurl() { _done "pushurl"; }
    mkdir -p $SANDBOX/tmp
    TMPDIR=$SANDBOX/tmp doctor audit > /dev/null
    [[ -e $XDG_STATE_HOME/hm/doctor-audit ]] || { print "no stamp after doctor audit"; exit 1; }
}

# How doctor reads its arguments: local or remote, and the mode
test_doctor_args() {
    jq() { :; }
    load_one doctor.sh
    _doctor_local() { print "local:$1"; }
    _doctor_remote() { print "remote:$1:${2-}"; }
    local args want out err
    for args want in \
        "" local: \
        hm local:hm accounts local:accounts server local:server machine local:machine \
        quick local:quick audit local:audit \
        work remote:work: "work quick" remote:work:quick "work hm" remote:work:hm "work audit" remote:work:audit; do
        eq "$(doctor ${=args})" "$want" "doctor $args"
    done
    for args in "work bogus" "quick hm" "a b c" --bogus -h- "work -x" "-x quick"; do
        err=$(doctor ${=args} 2>&1 > /dev/null)
        eq "$?" 2 "doctor $args: status"
        eq "$err" "usage: doctor [<ssh-host>] [hm|accounts|server|machine|quick|audit]" "doctor $args: usage"
    done
    err=$(doctor "" 2>&1 > /dev/null)
    eq "$?" 2 "doctor '': status"
    err=$(doctor "" quick 2>&1 > /dev/null)
    eq "$?" 2 "doctor '' quick: status"
}

# doctor quick runs only the local checks and never reaches the network
test_doctor_quick() {
    mac_only # hm applied reads link mtimes with BSD stat
    jq() { :; }
    load_one doctor.sh
    local c
    # (a) the q rows of the Mac personal plan, nothing else
    for c in hm_repo hm_applied claude gh key github_ssh github_signing wakatime apps hetzner server \
        shortcuts alfred touchid disk jobs backups reboot audit_age pushurl; do
        eval "_doctor_$c() { print -r -- $c >> \"\$SANDBOX/quick.ran\"; }"
    done
    : > $SANDBOX/quick.ran
    doctor quick > /dev/null
    eq "$(sort $SANDBOX/quick.ran | paste -sd' ' -)" \
        "alfred apps audit_age backups claude disk hm_applied hm_repo jobs key reboot shortcuts touchid wakatime" "quick picks"
    # (b) the real hm_repo, hm_applied and reboot, with every network command logged
    unfunction _doctor_hm_repo _doctor_hm_applied _doctor_reboot
    load_one doctor.sh
    hm_repo hmq
    local r=$SANDBOX/hmq/repo link=$SANDBOX/hmq/current-home sys=$SANDBOX/hmq/system out
    ln -s /nix/store/qqq-home $link
    ln -s system-1-link $sys
    touch -h -t 203001010000 $sys
    : > $SANDBOX/net.log
    for c in ssh gh nix softwareupdate _doctor_within; do
        eval "$c() { print -r -- $c >> \"\$SANDBOX/net.log\"; return 1; }"
    done
    git() { [[ " $* " == *" fetch "* ]] && print fetch >> $SANDBOX/net.log; command git "$@"; }
    local _doctor_quick=1
    HM_NAME=QUICK
    out=$(hm_doc _doctor_hm_repo $r)
    has "$out" "● hm repo (clean, pushed, up to date as of the last fetch)"
    out=$(hm_doc _doctor_hm_applied $r $link /nonexistent $sys)
    has "$out" "▲ hm applied: can't tell (not evaluated since the last change; run: doctor hm)"
    has "$out" "n=0"
    hm_doc _doctor_reboot > /dev/null
    eq "$(<$SANDBOX/net.log)" "" "no network command"
}

test_doctor_remote() {
    jq() { :; }
    load_one doctor.sh
    doctor a b 2> /dev/null
    eq "$?" 2 "doctor a b"
    doctor --bogus 2> /dev/null
    eq "$?" 2 "doctor --bogus"
    ssh() { return 255; }
    local err
    err=$(doctor work 2>&1)
    eq "$?" 1 "unreachable"
    eq "$err" "doctor: work unreachable" "unreachable message"
    ssh() { [[ ${@[-1]} == true ]] && return 0; print "remote ran: ${@[-1]}"; return 3; }
    has "$(doctor work)" "remote ran: zsh -lc 'source \"\$HM/scripts/source.sh\" && doctor'"
    doctor work > /dev/null
    eq "$?" 3 "remote status comes back"
    has "$(doctor work quick)" "remote ran: zsh -lc 'source \"\$HM/scripts/source.sh\" && doctor quick'"
    ssh() { [[ ${@[-1]} == true ]] && return 0; return 127; }
    err=$(doctor work 2>&1)
    eq "$?" 127 "no doctor there"
    has "$err" "pull hm on work"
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
