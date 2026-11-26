# shellcheck shell=bash
run_keyboard() {
    clone_repository https://github.com/s3nn1k/kanata-nova-42.git "$HOME/projects/personal/kanata-nova-42"

    "$HOME/projects/personal/kanata-nova-42/scripts/install.sh"
    "$HOME/projects/personal/kanata-nova-42/scripts/xremap-apply.sh"
}
