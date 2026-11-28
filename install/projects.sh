# shellcheck shell=bash
run_projects() {
    clone_repository https://github.com/s3nn1k/pi-agent.git "$HOME/.pi/agent"

    if [[ ! -f "$HOME/.pi/agent/install/managed-install.json" || ! -x "$HOME/.pi/agent/bin/pi" ]]; then
        echo "pi: managed install"
        curl -fsSL https://pi.dev/install.sh | sh
    else
        echo "pi: managed install уже стоит"
    fi

    command -v node >/dev/null 2>&1 || { echo "install: node недоступен; нужен для make init ~/.pi/agent" >&2; return 1; }
    command -v npm >/dev/null 2>&1 || { echo "install: npm недоступен; нужен для make init ~/.pi/agent" >&2; return 1; }

    make -C "$HOME/.pi/agent" init
    "$HOME/.pi/agent/bin/pi" update --extensions

    mkdir -p "$HOME/projects/work"

    local repository_entry repository_url destination
    local -a PERSONAL_REPOSITORIES=(
        "https://github.com/s3nn1k/nova-42|$HOME/projects/personal/nova-42"
        "https://github.com/s3nn1k/ci-cd.git|$HOME/projects/personal/ci-cd"
        "https://github.com/s3nn1k/kanata-nova-42.git|$HOME/projects/personal/kanata-nova-42"
        "https://github.com/s3nn1k/go-service-template.git|$HOME/projects/personal/go-service-template"
        "https://github.com/s3nn1k/share.git|$HOME/vaults/share"
        "https://github.com/s3nn1k/pi-sandbox.git|$HOME/pi-sandbox"
    )
    for repository_entry in "${PERSONAL_REPOSITORIES[@]}"; do
        repository_url="${repository_entry%%|*}"
        destination="${repository_entry#*|}"
        clone_repository "$repository_url" "$destination"
    done

    uvx mcp-grafana --help >/dev/null 2>&1 ||
        echo "install: prewarm mcp-grafana не прошёл; скачается при первом запуске" >&2

    if docker info >/dev/null 2>&1; then
        bash "$HOME/pi-sandbox/scripts/install.sh"
    else
        echo "pi-sandbox: docker недоступен (нет группы docker в сессии?) — после перелогина выполни scripts/install.sh projects"
    fi
}
