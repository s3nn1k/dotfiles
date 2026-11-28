#!/usr/bin/env bash
set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

check_platform() {
    local platform="$1" step function_name step_file platform_status=0
    (
        export DOTFILES_PLATFORM="$platform"
        # shellcheck source=/dev/null
        source "$repository_root/install/lib.sh"
        load_platform
        shopt -s nullglob
        for step_file in "$REPOSITORY"/install/*.sh; do
            [[ "$step_file" == */lib.sh ]] && continue
            # shellcheck source=/dev/null
            source "$step_file"
        done
        for step_file in "$PLATFORM_DIR"/install/*.sh; do
            # shellcheck source=/dev/null
            source "$step_file"
        done
        shopt -u nullglob
        for step in "${STEP_ORDER[@]}"; do
            declare -F "run_$step" >/dev/null || {
                printf '%s: нет run_%s\n' "$platform" "$step" >&2
                platform_status=1
            }
        done
        while IFS= read -r function_name; do
            case "$function_name" in
                run_*) ;;
                *) continue ;;
            esac
            step="${function_name#run_}"
            [[ " ${STEP_ORDER[*]} " == *" $step "* ]] && continue
            printf '%s: шаг %s не входит в STEP_ORDER\n' "$platform" "$step" >&2
            platform_status=1
        done < <(compgen -A function)
        exit "$platform_status"
    )
}

status=0
check_platform fedora || status=1
check_platform macos || status=1
exit "$status"
