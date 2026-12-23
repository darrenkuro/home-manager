INSTALL_TAG=(MAC LINUX)
INSTALL_PROFILE=(PERSONAL WORK)
REQUIRED_TOOLS=(cc grep)
_check_preamble || return 0

# run [file.c] [args…]
# Compile with cc -Wall -Wextra -Werror (lines containing //// left out), run
# ./a.out with [args…], then delete it. No file: every ./*.c, with no args.
run() {
    _help "$0" "$@" && return 0
    if [ $# -eq 0 ]; then
        cc -Wall -Wextra -Werror -x c <(grep -hv "////" ./*.c) || return
    else
        cc -Wall -Wextra -Werror -x c <(grep -v "////" "$1") || return
    fi
    ./a.out "${@:2}"
    local ret=$?
    /bin/rm a.out
    return $ret
}
