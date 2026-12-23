INSTALL_TAG=(MAC LINUX)
INSTALL_PROFILE=(PERSONAL WORK)
REQUIRED_TOOLS=(cc grep)
_check_preamble || return 0

run() {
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
