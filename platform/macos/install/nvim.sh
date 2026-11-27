# shellcheck shell=bash
run_nvim() {
    clone_or_pull https://github.com/s3nn1k/nvim.git "$HOME/.config/nvim"
    rm -rf "$HOME/.config/zenwritten_dark"

    if [ -x "$HOME/.config/nvim/scripts/install.sh" ]; then
        echo "running: ~/.config/nvim/scripts/install.sh"
        "$HOME/.config/nvim/scripts/install.sh"
    fi
}
