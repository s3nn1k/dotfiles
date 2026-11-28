# shellcheck shell=bash
# shellcheck disable=SC2034
STEP_ORDER=(base keyboard git keepassxc configs credentials obsidian projects neovim herdr)
# shellcheck disable=SC2034
STEPS_TAKING_ARGS=()
# shellcheck disable=SC2034
FINISH_NOTES=(
    "Happ: логин (TUN-режим и обход локальных сетей - см. ~/credentials/README.md)."
    "AirPlay-ресивер OFF: System Settings -> General -> AirDrop & Handoff (порты 5000/7000)."
    "Токены агента: ~/credentials/agents-credentials/ (git-credentials + kubeconfig/pgpass/pg_service.conf)."
    "mcp.json -> ~/.pi/agent/mcp.json (grafana-mcp; токен сервис-аккаунта из Grafana)."
    "Если herdr/config.toml обновлялся: herdr server reload-config (сервер конфиг сам не перечитывает)."
)

# TODO: убрать шаблон, когда обе машины переедут на ~/dotfiles и старый каталог dotfiles-mac будет удалён
# shellcheck disable=SC2034
LEGACY_LINK_PATTERN='*/dotfiles-mac/*'

require_platform() {
    [[ "$(uname -s)" == Darwin ]] || { echo "install: требуется macOS" >&2; return 1; }
    [[ "$EUID" != 0 ]] || { echo "install: запускай без sudo" >&2; return 1; }
}

seed_file() {
    local source="$REPOSITORY/$1" destination="$HOME/$2" extra_allowed="${3:-${LEGACY_LINK_PATTERN:-}}"
    [[ -f "$source" ]] || { echo "install: нет источника $source" >&2; return 1; }
    if [[ -L "$destination" ]]; then
        symlink_is_ours "$destination" "$extra_allowed" || return 1
        rm "$destination"
    elif [[ -e "$destination" ]]; then
        return 0
    fi
    mkdir -p "$(dirname "$destination")"
    cp "$source" "$destination"
    echo "seeded:  $destination"
}

platform_configs() {
    link_config "$PLATFORM_DIR/aerospace.toml" "$HOME/.aerospace.toml"

    local iterm_profiles="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
    mkdir -p "$iterm_profiles"
    link_config "$PLATFORM_DIR/iterm2.json" "$iterm_profiles/dotfiles.json"
    defaults write com.googlecode.iterm2 "Default Bookmark Guid" \
        -string "8F407364-0CD1-4EE5-8861-6C3FACFCC48E"
    echo "iterm2:  default profile set to 'Dotfiles'"
}


