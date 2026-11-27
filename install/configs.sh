# shellcheck shell=bash
run_configs() {
    link_config "$PLATFORM_DIR/zshrc" "$HOME/.zshrc"
    link_config "$PLATFORM_DIR/zprofile" "$HOME/.zprofile"
    link_config "$REPOSITORY/gitconfig" "$HOME/.gitconfig"
    link_config "$REPOSITORY/psqlrc" "$HOME/.psqlrc"

    platform_configs
}
