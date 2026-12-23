INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(git)
_check_preamble || return 0

# pull <repo> [dir]
# Clone github.com/darrenkuro/<repo> into [dir] (default: <repo>) and cd into it.
#
#   pull dotfiles          # ./dotfiles
#   pull dotfiles df       # ./df
pull() {
    _help "$0" "$@" && return 0
    git clone "https://github.com/darrenkuro/$1.git" "${2:-$1}" && cd "${2:-$1}" || return
}
