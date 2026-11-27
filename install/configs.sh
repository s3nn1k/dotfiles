# shellcheck shell=bash
run_configs() {
    link_config "$PLATFORM_DIR/zshrc" "$HOME/.zshrc"
    link_config "$PLATFORM_DIR/zprofile" "$HOME/.zprofile"
    link_config "$REPOSITORY/gitconfig" "$HOME/.gitconfig"
    link_config "$REPOSITORY/psqlrc" "$HOME/.psqlrc"

    mkdir -p "$CONFIGURATION_HOME/omp"
    link_config "$REPOSITORY/omp/prompt.omp.json" "$CONFIGURATION_HOME/omp/prompt.omp.json"

    platform_configs
}
