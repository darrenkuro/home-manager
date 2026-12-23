INSTALL_TAG=(MAC LINUX)
REQUIRED_TOOLS=(gh git)
_check_preamble || return 0

# git-init [dir] [--public]
# Start a GitHub repo: create [dir] (default: .), add an MIT LICENSE and an empty
# README, make the first commit, create darrenkuro/<dir name> (private unless
# --public) and push. Refuses inside a repo, over nested repos, or when the
# GitHub repo exists.
git-init() {
    _help "$0" "$@" && return 0
    setopt localoptions nounset pipefail

    local dir="${1:-.}"
    local public_flag="${2:-}"
    local visibility="--private"
    [[ "$public_flag" == "--public" ]] && visibility="--public"

    mkdir -p "$dir"
    cd "$dir" || return 1
    local repo_name
    repo_name="$(basename "$(pwd)")"

    if gh repo view "darrenkuro/$repo_name" > /dev/null 2>&1; then
        echo "🚫 Repository darrenkuro/$repo_name already exists on GitHub."
        return 1
    fi

    if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        echo "❌ Already inside a git repository!" >&2
        return 1
    fi

    if find . -type d -name ".git" -mindepth 2 -print -quit | grep -q .; then
        echo "🚫 Found existing Git repos inside subdirectories. Aborting." >&2
        return 1
    fi

    # Generate LICENSE from GitHub API
    gh api /licenses/mit --jq '.body' |
        sed "s/\[year\]/$(date +%Y)/g; s/\[fullname\]/Darren Kuro/g" > LICENSE || return 1
    [ -s LICENSE ] || { echo "🚫 LICENSE fetch came back empty. Aborting." >&2; return 1; }

    # Empty README
    touch README.md

    git init || return 1
    git add LICENSE README.md || return 1
    git commit -m "Initial commit" || return 1

    gh repo create "$repo_name" "$visibility" || return 1
    git remote add origin "https://github.com/darrenkuro/$repo_name.git" || return 1
    git push -u origin main || return 1

    echo "✅ Repo $repo_name initialized and pushed! ($visibility)"
}
