# Copy files in place — these need to be writable at runtime
# Variables (HM, XDG_CONFIG_HOME, HM_TAG, HM_NAME) are injected by Nix in home.nix

case $HM_TAG in
    MAC) VSCODE_DIR="$HOME/Library/Application Support/Code/User" ;;
    LINUX) VSCODE_DIR="$HOME/.config/Code/User" ;;
esac

# VSCode settings, so VSCode can change it freely without nix interfering
mkdir -p "$VSCODE_DIR"
cp "$HM/configs/vscode-settings.jsonc" "$VSCODE_DIR/settings.json"
chmod u+w "$VSCODE_DIR/settings.json"

# Colima `grader` profile (student-code sandbox), since colima writes its config back on start
if [[ $HM_TAG == "MAC" ]]; then
    mkdir -p "$XDG_CONFIG_HOME/colima/grader" "$HOME/Documents/42tirana/tmp/grader"
    cp "$HM/configs/colima-grader.yaml" "$XDG_CONFIG_HOME/colima/grader/colima.yaml"
    chmod u+w "$XDG_CONFIG_HOME/colima/grader/colima.yaml"
fi

# Tmux, since ft-linux needs it outside of nix
mkdir -p "$XDG_CONFIG_HOME/tmux"
cp "$HM/configs/tmux.conf" "$XDG_CONFIG_HOME/tmux/tmux.conf"
chmod u+w "$XDG_CONFIG_HOME/tmux/tmux.conf"

if [[ ${HM_NAME-} == "FT" ]]; then
    # Alacritty
    mkdir -p "$XDG_CONFIG_HOME/alacritty"
    cp "$HM/configs/alacritty.toml" "$XDG_CONFIG_HOME/alacritty/alacritty.toml"
    chmod u+w "$XDG_CONFIG_HOME/alacritty/alacritty.toml"

    # Tmux, add default command to always use nix env
    tmux_conf="$XDG_CONFIG_HOME/tmux/tmux.conf"
    tmp_conf="$tmux_conf.tmp"
    printf '%s\n' "set -g default-command 'exec /home/dlu/bin/nix-user-chroot \"$HOME/sgoinfre/nix\" zsh -l'" | cat - "$tmux_conf" > "$tmp_conf"
    mv "$tmp_conf" "$tmux_conf"

    # bin for autoload tmux and nix
    cat "$HM/configs/tmux-nix.sh" > "/home/dlu/bin/tmux-nix"
    chmod +x "/home/dlu/bin/tmux-nix"
fi
