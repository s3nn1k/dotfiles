# shellcheck shell=bash
run_base() {
    sudo dnf upgrade -y

    sudo dnf install -y curl jq make postgresql rsync python3 pipx uv ripgrep fd-find wl-clipboard acl kubectl shellcheck \
        util-linux-user fontconfig google-noto-sans-fonts unzip gcc gcc-c++ golang cmake neovim
    sudo dnf install -y --allowerasing nodejs24 nodejs24-npm nodejs24-bin nodejs24-npm-bin
}
