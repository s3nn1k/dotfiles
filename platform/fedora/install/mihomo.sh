# shellcheck shell=bash
install_mihomo() {
    download https://github.com/MetaCubeX/mihomo/releases/download/v1.19.33/mihomo-linux-amd64-v1.19.33.gz \
        132f6f3edf9a65e62f04853aed3358472e0b2b7666daa8419edfa2ddf5bb6323 "$CACHE/mihomo.gz"
    gunzip -c "$CACHE/mihomo.gz" > "$CACHE/mihomo"
    sudo install -m 755 "$CACHE/mihomo" /usr/local/bin/mihomo
    sudo install -d -m 755 /etc/mihomo/ui /etc/mihomo/providers
    mkdir -p "$CONFIGURATION_HOME/mihomo"
}

install_metacubexd() {
    download https://github.com/MetaCubeX/metacubexd/releases/download/v1.273.1/compressed-dist.tgz \
        a178e00b67acabcda2dcef00afa90be6a7bb261e466a67dad58c8478d9553603 "$CACHE/metacubexd.tgz"
    sudo tar -xzf "$CACHE/metacubexd.tgz" -C /etc/mihomo/ui
}

apply_mihomo_subscription() {
    TEMPLATE="$PLATFORM_DIR/mihomo/config.yaml.tmpl"
    SUBSCRIPTION_FILE="$CONFIGURATION_HOME/mihomo/subscription-url"
    CREDENTIALS_SUBSCRIPTION="$CREDENTIALS/mihomo/subscription-url"

    if [[ ! -f "$CREDENTIALS_SUBSCRIPTION" ]]; then
        echo "mihomo: нет $CREDENTIALS_SUBSCRIPTION - положи URL подписки в credentials" >&2
        return 0
    fi
    if is_git_crypt_locked "$CREDENTIALS_SUBSCRIPTION"; then
        echo "mihomo: подписка заперта - применится после scripts/unlock-gitcrypt.sh" >&2
        return 0
    fi

    cp "$CREDENTIALS_SUBSCRIPTION" "$SUBSCRIPTION_FILE"
    chmod 600 "$SUBSCRIPTION_FILE"

    subscription="$(head -n 1 "$SUBSCRIPTION_FILE")"
    subscription="${subscription//[[:space:]]/}"
    [[ -n "$subscription" ]] || { echo "mihomo: $SUBSCRIPTION_FILE пуст" >&2; return 1; }
    [[ "$subscription" == https://* ]] || { echo "mihomo: подписка должна начинаться с https://" >&2; return 1; }

    subscription="${subscription//\\/\\\\}"
    subscription="${subscription//&/\\&}"
    subscription="${subscription//|/\\|}"

    sudo install -d -m 755 /etc/mihomo
    temporary_config="$(mktemp)"
    chmod 600 "$temporary_config"
    trap 'rm -f "$temporary_config"' EXIT
    sed "s|__SUBSCRIPTION_URL__|$subscription|" "$TEMPLATE" > "$temporary_config"
    sudo install -m 600 "$temporary_config" /etc/mihomo/config.yaml
    rm -f "$temporary_config"
    trap - EXIT
    sudo install -m 644 "$PLATFORM_DIR/mihomo/mihomo.service" /etc/systemd/system/mihomo.service
    sudo systemctl daemon-reload
    sudo systemctl enable --now mihomo
    sudo rm -f /etc/mihomo/providers/subscription.yaml
    sudo systemctl restart mihomo
}

run_mihomo() {
    install_mihomo
    install_metacubexd
    apply_mihomo_subscription
    [[ -f /etc/mihomo/config.yaml ]] || return 0
    sudo systemctl is-active --quiet mihomo || {
        echo "install: служба mihomo неактивна" >&2
        return 1
    }
}
