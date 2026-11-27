# shellcheck shell=bash
run_pi-agent() {
    clone_repository https://github.com/s3nn1k/pi-agent.git "$HOME/.pi/agent"

    local node_version
    node_version="$(node -p 'process.versions.node' 2>/dev/null)" ||
        { echo "install: node недоступен; требуется Node.js >= 22.19" >&2; return 1; }
    node -e 'const [major, minor] = process.versions.node.split(".").map(Number); if (major < 22 || (major === 22 && minor < 19)) process.exit(1)' ||
        { echo "install: требуется Node.js >= 22.19, найдено $node_version" >&2; return 1; }

    platform_pi_runtime

    [[ -n "${PI_RUNTIME_BIN:-}" && -x "$PI_RUNTIME_BIN" ]] || {
        echo "install: pi не установлен (шаг base и platform_pi_runtime)" >&2
        return 1
    }

    make -C "$HOME/.pi/agent" init
    "$PI_RUNTIME_BIN" update --extensions
}
