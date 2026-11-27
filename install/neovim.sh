# shellcheck shell=bash
run_neovim() {
    clone_repository https://github.com/s3nn1k/nvim.git "$CONFIGURATION_HOME/nvim"
    "$CONFIGURATION_HOME/nvim/scripts/install.sh"
}
