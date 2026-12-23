INSTALL_TAG=(MAC) # needs `open`
INSTALL_PROFILE=(PERSONAL WORK)
REQUIRED_TOOLS=(fd fzf tr open)
_check_preamble || return 0

# search [fd args…]
# Pick one of the files fd finds with fzf and open it with `open`.
#
#   search -e pdf invoice  # PDFs whose name matches "invoice"
search() {
    _help "$0" "$@" && return 0
    fd "$@" | fzf -0 | tr -d "\n" | xargs -0 open
}
