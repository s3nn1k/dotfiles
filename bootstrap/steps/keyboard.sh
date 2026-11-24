# shellcheck shell=bash
run_keyboard() {
    clone_repository https://github.com/s3nn1k/kanata-nova-42.git "$HOME/projects/personal/kanata-nova-42"

    sudo dnf -y copr enable alternateved/kanata
    sudo dnf install -y kanata

    sudo "$HOME/projects/personal/kanata-nova-42/apply.sh"
    "$HOME/projects/personal/kanata-nova-42/scripts/xremap-apply.sh"
}
