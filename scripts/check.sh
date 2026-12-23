#!/usr/bin/env bash
# The commit gate: syntax, shellcheck, tests, and an eval of every nix config.
#
#   scripts/check.sh          all four parts
#   scripts/check.sh --fast   skip the nix evals
#
# One line per file or config; failures print their output. Exits 1 if any part failed.
cd "$(dirname "$0")/.." || exit 1

fast=false
case "${1-}" in
    "") ;;
    --fast) fast=true ;;
    *)
        echo "usage: scripts/check.sh [--fast]" >&2
        exit 2
        ;;
esac

failed=0
errf=$(mktemp "${TMPDIR:-/tmp}/hm-check.XXXXXX") || exit 1
trap 'rm -f "$errf"' EXIT
ok() { printf '  ok    %s\n' "$1"; }
bad() {
    printf '  FAIL  %s\n' "$1"
    [ -n "${2-}" ] && printf '%s\n' "$2" | sed 's/^/        /'
    failed=1
}

zsh_files=(functions/*.sh tests/*.zsh
    scripts/{source,load-nix,nix-prepend-path,ssh-keychain,repeat-rate}.sh travel.sh)
bash_files=(scripts/copy-files.sh travel.sh)
for f in scripts/*.sh; do
    head -1 "$f" | grep -q '^#!.*bash' && bash_files+=("$f")
done

# Files only zsh can parse (zsh-only expansions such as ${(@k)…}, ${path:#…}),
# so shellcheck's bash parser misreads them
zsh_only=(functions/tidy.sh functions/noise.sh functions/anki-backup.sh functions/anki-restore.sh
    scripts/nix-prepend-path.sh tests/*.zsh)

echo "1. syntax"
for f in "${zsh_files[@]}"; do
    if out=$(zsh -n "$f" 2>&1); then ok "zsh -n $f"; else bad "zsh -n $f" "$out"; fi
done
for f in "${bash_files[@]}"; do
    if out=$(bash -n "$f" 2>&1); then ok "bash -n $f"; else bad "bash -n $f" "$out"; fi
done

echo "2. shellcheck"
if ! command -v shellcheck > /dev/null 2>&1; then
    echo "  skipped (shellcheck not installed)"
else
    for f in $(printf '%s\n' "${zsh_files[@]}" "${bash_files[@]}" | sort -u); do
        case " ${zsh_only[*]} " in *" $f "*) continue ;; esac
        if out=$(shellcheck "$f" 2>&1); then ok "$f"; else bad "$f" "$out"; fi
    done
fi

echo "3. tests"
if out=$(zsh -f tests/functions.zsh 2>&1); then
    ok "tests/functions.zsh ($(printf '%s\n' "$out" | tail -1))"
else
    bad "tests/functions.zsh" "$out"
fi

echo "4. nix"
if $fast; then
    echo "  skipped (--fast)"
elif ! command -v nix > /dev/null 2>&1; then
    bad "nix not on PATH"
else
    git status --porcelain -uall | grep -q '^?? .*\.nix$' &&
        echo "  warn  untracked .nix files (the flake does not see them): $(git status --porcelain -uall | grep '^?? .*\.nix$' | cut -c4- | tr '\n' ' ')"
    for set in homeConfigurations darwinConfigurations; do
        attr=activationPackage.drvPath
        [ "$set" = darwinConfigurations ] && attr=system.drvPath
        if ! names=$(nix eval --json ".#$set" --apply builtins.attrNames 2> "$errf"); then
            bad "$set" "$(grep -v 'is dirty' "$errf")"
            continue
        fi
        for m in $(printf '%s' "$names" | tr -d '[]"' | tr ',' ' '); do
            if out=$(nix eval --raw ".#$set.$m.$attr" 2> "$errf"); then
                ok "$set.$m $out"
            else
                bad "$set.$m" "$(grep -v 'is dirty' "$errf")"
            fi
        done
    done
fi

[ "$failed" -eq 0 ] && echo "all green" || echo "FAILED"
exit "$failed"
