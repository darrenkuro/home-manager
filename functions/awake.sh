INSTALL_TAG=(MAC)
REQUIRED_TOOLS=(caffeinate)
_check_preamble || return 0

# awake [off | lid | -t SECS | -w PID | <cmd> …]
# Keep display + system awake (Amphetamine replacement). `s` is AC-only.
# `lid` (sudo) also survives closing the lid, on battery; `awake off` undoes it.
# Runs detached so the shell is free; `awake off` lets the Mac sleep again.
# A new `awake`/`-t`/`-w` replaces the running one. `awake <cmd>` stays in the
# foreground, since caffeinate lives exactly as long as the command.
#
# Examples:
#   awake             # on until `awake off`
#   awake off
#   awake lid         # walk around with the lid closed
#   awake -t 3600     # one hour, in the background
#   awake make re     # only while the build runs
awake() {
    _help "$0" "$@" && return 0
    local PID_FILE="/tmp/awake.pid"

    if [ "$1" = lid ]; then
        sudo pmset -a disablesleep 1 && echo "💻 lid-close sleep off — \`awake off\` to restore"
        return
    fi

    if [ $# -gt 0 ] && [ "$1" != off ] && [ "${1#-}" = "$1" ]; then
        caffeinate -dims "$@"
        return
    fi

    # Stop the running one: `off`, or about to be replaced
    if [ -f "$PID_FILE" ]; then
        kill "$(cat "$PID_FILE")" 2> /dev/null
        /bin/rm "$PID_FILE"
    fi
    if [ "$1" = off ]; then
        if pmset -g | grep -q 'SleepDisabled[[:space:]]*1'; then
            sudo pmset -a disablesleep 0
        fi
        echo "😴 awake off"
        return 0
    fi

    caffeinate -dims "$@" &
    disown
    echo $! > "$PID_FILE"
    echo "☕ awake on (pid $!) — \`awake off\` to stop"
}
