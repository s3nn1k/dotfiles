# shellcheck shell=bash
# shellcheck disable=SC2034
STEP_ORDER=(base keyboard git keepassxc configs credentials obsidian pi-agent projects neovim herdr)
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

require_platform() {
    [[ "$(uname -s)" == Darwin ]] || { echo "install: требуется macOS" >&2; return 1; }
    [[ "$EUID" != 0 ]] || { echo "install: запускай без sudo" >&2; return 1; }
}

seed_file() {
    local source="$REPOSITORY/$1" destination="$HOME/$2" extra_allowed="${3:-}"
    [[ -f "$source" ]] || { echo "install: нет источника $source" >&2; return 1; }
    if [[ -L "$destination" ]]; then
        if [[ ! -e "$destination" ]]; then
            rm "$destination"
        else
            local resolved_destination
            resolved_destination="$(readlink -f "$destination")" || {
                echo "install: $destination неразрешимая ссылка; перенеси вручную и повтори" >&2
                return 1
            }
            # shellcheck disable=SC2053
            if [[ "$resolved_destination" == "$REPOSITORY"/* ]] ||
                { [[ -n "$extra_allowed" ]] && [[ "$resolved_destination" == $extra_allowed ]]; }; then
                rm "$destination"
            else
                echo "install: $destination не наш симлинк; перенеси вручную и повтори" >&2
                return 1
            fi
        fi
    elif [[ -e "$destination" ]]; then
        return 0
    fi
    mkdir -p "$(dirname "$destination")"
    cp "$source" "$destination"
    echo "seeded:  $destination"
}

platform_herdr_setup() {
    local bridge_source="$HOME/pi-sandbox/platform/macos/launchagents/com.pi-sandbox-macos.herdr-bridge.plist"
    local bridge_target="$HOME/Library/LaunchAgents/com.pi-sandbox-macos.herdr-bridge.plist"
    [[ -f "$bridge_source" ]] || {
        echo "install: нет $bridge_source - сначала запусти scripts/install.sh projects" >&2
        return 1
    }

    local legacy_link
    for legacy_link in herdr-ws-focus wt git-crypt-repo git-crypt-textconv credentials-setup git-cred-read; do
        rm -f "$LOCAL_BIN/$legacy_link"
    done
    rm -rf "$HOME/.local/share/git-crypt"

    launchctl bootout "gui/$(id -u)/com.s3nn1k.herdr-bridge" >/dev/null 2>&1 || true
    launchctl bootout "gui/$(id -u)/com.pi-sandbox.herdr-bridge" >/dev/null 2>&1 || true
    launchctl bootout "gui/$(id -u)/com.pi-sandbox-macos.herdr-bridge" >/dev/null 2>&1 || true
    sed "s|__HOME__|$HOME|" "$bridge_source" > "$bridge_target.tmp"
    mv -f "$bridge_target.tmp" "$bridge_target"
    launchctl bootstrap "gui/$(id -u)" "$bridge_target" && echo "herdr-bridge: agent loaded"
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

platform_pi_runtime() {
    PI_RUNTIME_BIN="$(brew --prefix)/bin/pi"
}

platform_projects_extra() {
    uvx mcp-grafana --help >/dev/null 2>&1 ||
        echo "install: prewarm mcp-grafana не прошёл; скачается при первом запуске" >&2

    bash "$HOME/pi-sandbox/scripts/install.sh"
}
