# shellcheck shell=bash
run_base() {
    sudo dnf upgrade -y

    sudo dnf install -y curl

    if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]]; then
        download https://download.docker.com/linux/fedora/docker-ce.repo \
            1434467cd0e33b0ad10f7008cf6a6643305c003a3e48b1c18fc2cdc7e0357219 "$CACHE/docker-ce.repo"
        sudo install -m 644 "$CACHE/docker-ce.repo" /etc/yum.repos.d/docker-ce.repo
    fi
    if [[ ! -f /etc/yum.repos.d/librewolf.repo ]]; then
        download https://repo.librewolf.net/librewolf.repo \
            0706a3f9295f538e3f590fa738fc254884eb58182c93e9ed0bdf4a20d395a392 "$CACHE/librewolf.repo"
        sudo install -D -m 644 "$CACHE/librewolf.repo" /etc/yum.repos.d/librewolf.repo
    fi

    sudo dnf install -y \
        zsh zsh-autosuggestions zsh-syntax-highlighting \
        git git-crypt gh glab \
        keepassxc \
        dnf5-plugin-automatic audit-rules \
        jq make postgresql rsync python3 pipx uv ripgrep fd-find wl-clipboard acl kubectl shellcheck \
        util-linux-user fontconfig google-noto-sans-fonts unzip gcc gcc-c++ golang cmake neovim

    install_go_tools

    sudo dnf install -y \
        docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    sudo dnf install -y librewolf

    sudo dnf install -y --allowerasing nodejs24 nodejs24-npm nodejs24-bin nodejs24-npm-bin

    link_config "$PLATFORM_DIR/systemd/user/ssh-agent.service" "$CONFIGURATION_HOME/systemd/user/ssh-agent.service"
    systemctl --user daemon-reload
    systemctl --user enable --now ssh-agent.service
}
