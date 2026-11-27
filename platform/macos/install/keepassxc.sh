# shellcheck shell=bash
run_keepassxc() {
    mkdir -p "$HOME/Library/Application Support/keepassxc"
    # TODO: убрать шаблон легаси-ссылки, когда обе машины переедут на ~/dotfiles и старый каталог dotfiles-mac будет удалён
    seed_file keepassxc/keepassxc.ini "Library/Application Support/keepassxc/keepassxc.ini" '*/dotfiles-mac/*'
}
