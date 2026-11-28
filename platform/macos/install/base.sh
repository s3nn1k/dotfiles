# shellcheck shell=bash
run_base() {
    if ! xcode-select -p >/dev/null 2>&1; then
        echo "CLT: missing — installer opened, click through (waiting)…"
        xcode-select --install >/dev/null 2>&1 || true
        local waited=0
        until xcode-select -p >/dev/null 2>&1; do
            sleep 5
            waited=$((waited + 5))
            if [ "$waited" -ge 900 ]; then
                echo "CLT: not installed after 15 min — rerun install.sh" >&2
                return 1
            fi
        done
    fi

    if ! command -v brew >/dev/null 2>&1; then
        echo "brew: installing…"
        NONINTERACTIVE=1 /bin/bash -c \
          "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        local brew_bin
        for brew_bin in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            [ -x "$brew_bin" ] && eval "$($brew_bin shellenv)" && break
        done
    fi

    echo "applying Brewfile…"
    local tap
    for tap in hashicorp/tap int128/kubelogin jandedobbeleer/oh-my-posh nikitabobko/tap; do
        brew trust "$tap" >/dev/null 2>&1 || true
    done
    brew bundle --file "$PLATFORM_DIR/Brewfile"
    chmod g-w "$(brew --prefix)/share" 2>/dev/null || true

    install_go_tools

    local happ_bin="/Applications/Happ.app/Contents/MacOS" core
    for core in tun/sing-box core/xray; do
        if [ -f "$happ_bin/$core" ] \
            && sudo chown root:wheel "$happ_bin/$core" \
            && sudo chmod u+s "$happ_bin/$core"; then
            echo "happ:    $core -> setuid root"
        else
            echo "warn: happ: $core -> setuid skipped (missing or sudo refused)" >&2
        fi
    done
}
