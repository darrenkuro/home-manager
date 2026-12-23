INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(git)
_check_preamble || return 0

pull() {
    git clone "https://github.com/darrenkuro/$1.git" "${2:-$1}" && cd "${2:-$1}" || return
}
