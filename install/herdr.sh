# shellcheck shell=bash
run_herdr() {
    platform_herdr_setup

    link_config "$REPOSITORY/herdr/config.toml" "$CONFIGURATION_HOME/herdr/config.toml"

    herdr integration install pi >/dev/null 2>&1 || true

    install_command "$REPOSITORY/herdr/bin/herdr-ws.sh" herdr-ws

    rm -f "$LOCAL_BIN/herdr-agent-rename"
}
