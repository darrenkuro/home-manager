INSTALL_TAG=(MAC)
INSTALL_PROFILE=(PERSONAL)
REQUIRED_TOOLS=(ssh)
_check_preamble || return 0

# clipreset [host]
# Get Universal Clipboard (copy on one Mac, paste on the other) going again
# when it stops while Handoff and Universal Control still work. Restarts
# useractivityd, the agent that advertises a copy and hears the other Mac's,
# on this Mac and on the other one over ssh (default `work`): either side can
# be the stuck one, the logs do not say which, and a restart costs a second.
# Never touches pboard: killing that is what wedges the link
# (.claude/lessons.md). Laptop-only, like btreset.
#
# Examples:
#   clipreset           # this Mac and the iMac
#   clipreset mini      # this Mac and another Mac, by ssh host
clipreset() {
    _help "$0" "$@" && return 0
    local host="${1:-work}" failed=0
    # One POSIX sh snippet, run locally or on the remote side: launchd brings
    # the agent back by itself, so wait until it is there again.
    # shellcheck disable=SC2016  # expands where it runs, not here
    local restart='killall useractivityd 2> /dev/null
        for i in 1 2 3 4 5 6 7 8 9 10; do
            sleep 1
            pgrep -x useractivityd > /dev/null && exit 0
        done
        exit 1'

    if sh -c "$restart"; then
        echo "clipreset: this Mac restarted"
    else
        echo "clipreset: useractivityd did NOT come back on this Mac — log out and in" >&2
        failed=1
    fi

    if ! ssh -o BatchMode=yes -o ConnectTimeout=10 "$host" true 2> /dev/null; then
        echo "clipreset: $host unreachable, only this Mac was restarted" >&2
        return 1
    fi
    if ssh -o BatchMode=yes "$host" "$restart"; then
        echo "clipreset: $host restarted"
    else
        echo "clipreset: useractivityd did NOT come back on $host — log out and in there" >&2
        failed=1
    fi

    [ "$failed" -eq 0 ] && echo "clipreset: copy something in about 10 s to test"
    return "$failed"
}
