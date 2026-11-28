#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/../install/lib.sh"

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

step_takes_args() {
    local allowed
    for allowed in ${STEPS_TAKING_ARGS[@]+"${STEPS_TAKING_ARGS[@]}"}; do
        [[ "$allowed" == "$1" ]] && return 0
    done
    return 1
}

main() {
    local arg step_name full_run=false
    local -a selected=() forwarded=()
    if (( $# == 0 )); then
        full_run=true
        selected=("${STEP_ORDER[@]}")
    elif [[ "$1" == "--list" && $# -eq 1 ]]; then
        for step_name in "${STEP_ORDER[@]}"; do
            printf '%s\n' "$step_name"
        done
        return 0
    else
        for arg in "$@"; do
            if [[ " ${STEP_ORDER[*]} " == *" $arg "* ]]; then
                if [[ ${#forwarded[@]} -gt 0 ]]; then
                    echo "install: аргументы уже переданы шагу ${selected[0]}; $arg не может быть вторым шагом" >&2
                    exit 2
                fi
                selected+=("$arg")
            elif [[ ${#selected[@]} -eq 1 ]]; then
                forwarded+=("$arg")
            else
                echo "install: неизвестный шаг: $arg (см. --list)" >&2
                exit 2
            fi
        done
        if [[ ${#forwarded[@]} -gt 0 ]] && ! step_takes_args "${selected[0]}"; then
            echo "install: шаг ${selected[0]} не принимает аргументы: ${forwarded[*]}" >&2
            exit 2
        fi
    fi

    require_platform
    platform_preflight
    mkdir -p "$CACHE" "$LOCAL_BIN"

    for step_name in "${selected[@]}"; do
        "run_$step_name" ${forwarded[@]+"${forwarded[@]}"}
    done

    if [[ "$full_run" != true ]]; then
        return 0
    fi
    platform_after_steps
    local note
    for note in ${FINISH_NOTES[@]+"${FINISH_NOTES[@]}"}; do
        printf '%s\n' "$note"
    done
    if is_git_crypt_locked "$CREDENTIALS/git/gitconfig"; then
        printf '%s\n' "Секреты заперты: scripts/unlock-gitcrypt.sh (ключ credentials)"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
