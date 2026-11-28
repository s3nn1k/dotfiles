# shellcheck shell=bash
# shellcheck disable=SC2034
CACHE_FILES=()
# shellcheck disable=SC2034
STEP_ORDER=(base mihomo hardening keyboard git keepassxc configs themes credentials obsidian projects neovim herdr docker librewolf cleanup)
# shellcheck disable=SC2034
STEPS_TAKING_ARGS=(cleanup)
# shellcheck disable=SC2034
KEEPASSXC_INI="$CONFIGURATION_HOME/keepassxc/keepassxc.ini"
# shellcheck disable=SC2034
FINISH_NOTES=(
    "Готово. Выйди из сессии и войди снова для zsh и группы docker, затем повтори scripts/install.sh projects (инсталл pi-sandbox)"
    "Hardening: один раз sudo grub2-setpassword - пароль GRUB от несанкционированного редактирования; после hardening sudo спросит пароль снова"
    "LibreWolf: профили создай в панели браузера и перезапусти scripts/install.sh librewolf (user.js, тема и политики лягут в каждый профиль); закладки - Ctrl+Shift+O -> Export Bookmarks to HTML в ~/credentials/librewolf/bookmarks.<профиль>.html, на другой машине - Import Bookmarks from HTML того же файла."
    "VPN: смена подписки - ~/credentials/mihomo/subscription-url + scripts/install.sh mihomo, панель http://127.0.0.1:9090/ui."
)

# TODO: убрать шаблон, когда обе машины переедут на ~/dotfiles и старый каталог dotfiles-fedora будет удалён
# shellcheck disable=SC2034
LEGACY_LINK_PATTERN='*/dotfiles-fedora/*'

require_platform() {
    [[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || {
        echo "install: требуется Fedora Sway x86_64" >&2
        return 1
    }
    [[ "$EUID" != 0 ]] || { echo "install: запускай без sudo" >&2; return 1; }
    [[ -f /etc/os-release ]] || return 1
    # shellcheck disable=SC1091
    . /etc/os-release
    [[ "$ID" == fedora && "$CONFIGURATION_HOME" == /* && -f /etc/sway/config && -f /etc/default/grub ]] || {
        echo "install: требуется установленная Fedora Sway с GRUB" >&2
        return 1
    }
}

checksum_matches() {
    printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
}

verify_checksum() {
    printf '%s  %s\n' "$1" "$2" | sha256sum --check
}

download() {
    local url="$1" checksum="$2" destination="$3"
    CACHE_FILES+=("$destination")
    if [[ -f "$destination" ]] && checksum_matches "$checksum" "$destination"; then
        return
    fi
    curl --fail --location --show-error --retry 2 --connect-timeout 15 --max-time 300 \
        --proto '=https' --tlsv1.2 --output "$destination.part" "$url"
    verify_checksum "$checksum" "$destination.part"
    mv "$destination.part" "$destination"
}

install_system_file() {
    local source="$1" destination="$2"
    [[ -f "$source" ]] || { echo "install: нет источника $source" >&2; return 1; }
    if sudo test -e "$destination" || sudo test -L "$destination"; then
        if sudo test -f "$destination" && ! sudo test -L "$destination" &&
            sudo cmp -s "$source" "$destination"; then
            return
        fi
        echo "install: $destination занят чужим содержимым; перенеси вручную и повтори" >&2
        return 1
    fi
    sudo install -D -m 644 "$source" "$destination"
}

prune_cache() {
    local cached registered
    [[ -n "$CACHE" && -d "$CACHE" ]] || return 0
    for cached in "$CACHE"/*; do
        [[ -e "$cached" || -L "$cached" ]] || continue
        for registered in ${CACHE_FILES[@]+"${CACHE_FILES[@]}"}; do
            [[ "$cached" == "$registered" ]] && continue 2
        done
        rm -rf -- "$cached"
        echo "pruned:  $cached"
    done
}

platform_preflight() {
    sudo -v
}

platform_git_setup() {
    link_config "$PLATFORM_DIR/systemd/user/git-sync.service" "$CONFIGURATION_HOME/systemd/user/git-sync.service"
    link_config "$PLATFORM_DIR/systemd/user/git-sync.timer" "$CONFIGURATION_HOME/systemd/user/git-sync.timer"
    systemctl --user daemon-reload
    systemctl --user enable --now git-sync.timer
}

platform_herdr_setup() {
    download https://github.com/herdrdev/herdr/releases/download/v0.9.5/herdr-linux-x86_64 \
        14d9e8bc8b4a9e0118d77c32266f76d461f09b40342eb23752960bd89f59929d "$CACHE/herdr"
    install -m 755 "$CACHE/herdr" "$LOCAL_BIN/herdr"
    herdr --version
}

platform_configs() {
    download https://github.com/JanDeDobbeleer/oh-my-posh/releases/download/v31.9.1/posh-linux-amd64 \
        574074a4e84797180e0bda0d133da5f01fbda89ecdb450134c7e566b9a389212 "$CACHE/oh-my-posh"
    install -m 755 "$CACHE/oh-my-posh" "$LOCAL_BIN/oh-my-posh"

    local shell
    shell="$(command -v zsh)"
    if [[ "$(getent passwd "$(id -un)" | cut -d: -f7)" != "$shell" ]]; then
        chsh -s "$shell"
    fi

    install_command "$PLATFORM_DIR/swayidle/swayidle-laptop.py" swayidle-laptop

    local output
    output="$(swaymsg -r -t get_outputs | jq -re '
        [.[] | select(.active == true and (.name | test("^eDP-[0-9]+$"))) | .name]
        | if length == 1 then .[0] else error("expected one active eDP output") end
    ')" || { echo "install: нужен один активный eDP-экран; запусти из Sway" >&2; return 1; }

    local output_conf output_line
    output_conf="$CONFIGURATION_HOME/sway/output.conf"
    output_header="# generated by dotfiles"
    output_line="output $output scale 2.25"
    mkdir -p "$CONFIGURATION_HOME/sway"
    if [[ -L "$output_conf" ]]; then
        symlink_is_ours "$output_conf" "${LEGACY_LINK_PATTERN:-}" || return 1
        rm "$output_conf"
    elif [[ -e "$output_conf" && "$(head -n 1 "$output_conf" 2>/dev/null)" != "$output_header" ]] &&
        [[ "$(cat "$output_conf" 2>/dev/null)" != "$output_line" ]]; then
        echo "install: $output_conf занят чужим содержимым; перенеси вручную и повтори" >&2
        return 1
    fi
    printf '%s\n%s\n' "$output_header" "$output_line" > "$output_conf"

    local name
    for name in sway/config sway/config.d/90-swayidle.conf sway/desktop.conf \
        sway/background.conf swaylock/config foot/foot.ini rofi/config.rasi \
        waybar/config.jsonc waybar/style.css waybar/lang.sh waybar/mihomo-status.sh \
        dunst/dunstrc \
        gtk-3.0/settings.ini gtk-3.0/gtk.css gtk-4.0/settings.ini gtk-4.0/gtk.css fontconfig/fonts.conf \
        environment.d/qt-theme.conf; do
        link_config "$PLATFORM_DIR/$name" "$CONFIGURATION_HOME/$name"
    done

    sway -C -c "$CONFIGURATION_HOME/sway/config"
    foot --check-config --config="$CONFIGURATION_HOME/foot/foot.ini"
    rofi -config "$CONFIGURATION_HOME/rofi/config.rasi" -dump-theme >/dev/null
    swaymsg reload
    systemctl --user restart dunst.service
}

platform_after_unlock() {
    "$REPOSITORY/scripts/install.sh" mihomo
}

platform_after_steps() {
    prune_cache
}
