# shellcheck shell=bash
REPOSITORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export PATH="$HOME/.local/bin:$PATH"
# shellcheck disable=SC2034
CACHE="$HOME/.cache/dotfiles"
# shellcheck disable=SC2034
CONFIGURATION_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
LOCAL_BIN="$HOME/.local/bin"

RETRY_STOP=255

retry() {
    local description="$1" target="$2" action="$3" attempt action_status
    shift 3
    for attempt in 1 2 3; do
        action_status=0
        "$action" "$@" || action_status=$?
        [[ "$action_status" == 0 || "$action_status" == "$RETRY_STOP" ]] && return "$action_status"
        echo "install: $description (попытка $attempt): $target" >&2
        [[ "$attempt" == 3 ]] && return 1
        sleep 3
    done
}

symlink_is_ours() {
    local destination="$1" extra_allowed="${2:-}" resolved_destination
    [[ -L "$destination" ]] || return 1
    if [[ ! -e "$destination" ]]; then
        return 0
    fi
    resolved_destination="$(readlink -f "$destination")" || {
        echo "install: $destination неразрешимая ссылка; перенеси вручную и повтори" >&2
        return 1
    }
    # shellcheck disable=SC2053
    if [[ "$resolved_destination" == "$REPOSITORY"/* ]] ||
        { [[ -n "$extra_allowed" ]] && [[ "$resolved_destination" == $extra_allowed ]]; }; then
        return 0
    fi
    echo "install: $destination не наш симлинк; перенеси вручную и повтори" >&2
    return 1
}

link_config() {
    local source="$1" destination="$2" extra_allowed="${3:-${LEGACY_LINK_PATTERN:-}}"
    local resolved_source
    [[ -f "$source" || -d "$source" ]] || { echo "install: нет источника $source" >&2; return 1; }
    resolved_source="$(readlink -f "$source")" || {
        echo "install: не удалось разрешить источник $source" >&2
        return 1
    }
    if [[ -L "$destination" ]]; then
        if [[ -e "$destination" && "$(readlink -f "$destination" 2>/dev/null)" == "$resolved_source" ]]; then
            return 0
        fi
        symlink_is_ours "$destination" "$extra_allowed" || return 1
        rm "$destination"
    elif [[ -e "$destination" ]]; then
        echo "install: $destination существует; перенеси вручную и повтори" >&2
        return 1
    fi
    mkdir -p "$(dirname "$destination")"
    ln -s "$resolved_source" "$destination"
}

is_git_crypt_locked() {
    [[ -f "$1" ]] || return 1
    printf '\000GITCRYPT' | cmp -s - <(head -c 9 "$1")
}

install_command() {
    local source="$1" name="$2"
    [[ -f "$source" ]] || { echo "install: нет источника $source" >&2; return 1; }
    [[ -x "$source" ]] || { echo "install: $source не исполняемый; chmod +x и повтори" >&2; return 1; }
    link_config "$source" "$LOCAL_BIN/$name" || return 1
    echo "command: $LOCAL_BIN/$name -> $source"
}

normalize_git_url() {
    local url="$1"
    url="${url%/}"
    url="${url%.git}"
    printf '%s\n' "$url"
}

pull_once() {
    local destination="$1" pull_output
    if pull_output="$(LC_ALL=C git -C "$destination" pull --ff-only 2>&1)"; then
        echo "updated:  $destination"
        return 0
    fi
    if printf '%s\n' "$pull_output" | grep -q 'would be overwritten by merge\|cannot pull with rebase\|Please commit your changes'; then
        echo "install: pull пропущен, локальные изменения не тронуты: $destination" >&2
        return 0
    fi
    if printf '%s\n' "$pull_output" | grep -qi 'not possible to fast-forward\|divergent branches'; then
        echo "install: $destination разошёлся с origin; разрули вручную и перезапусти" >&2
        return "$RETRY_STOP"
    fi
    return 1
}

update_repository() {
    local destination="$1" retry_status=0
    retry "pull не прошёл" "$destination" pull_once "$destination" || retry_status=$?
    [[ "$retry_status" == "$RETRY_STOP" ]] && return 1
    [[ "$retry_status" == 0 ]] && return 0
    echo "install: pull не прошёл после повторов; продолжаю с текущим состоянием: $destination" >&2
    return 0
}

clone_once() {
    local url="$1" destination="$2"
    if git clone "$url" "$destination"; then
        echo "cloned:  $destination"
        return 0
    fi
    rm -rf -- "$destination"
    return 1
}

clone_repository() {
    local url="$1" destination="$2" origin
    if [[ -e "$destination" || -L "$destination" ]]; then
        [[ -d "$destination/.git" ]] || {
            echo "install: unexpected directory: $destination" >&2
            return 1
        }
        origin="$(git -C "$destination" remote get-url origin)" || {
            echo "install: cannot read origin: $destination" >&2
            return 1
        }
        [[ "$(normalize_git_url "$origin")" == "$(normalize_git_url "$url")" ]] || {
            echo "install: unexpected origin for $destination: $origin" >&2
            return 1
        }
        update_repository "$destination"
    else
        mkdir -p "$(dirname "$destination")"
        retry "клон не прошёл" "$url" clone_once "$url" "$destination"
    fi
}

adopt_clone() {
    local url="$1" destination="$2" temporary status_output tree_file repo_path
    if [[ ! -d "$destination" || -L "$destination" ]]; then
        clone_repository "$url" "$destination"
        return
    fi
    if [[ -L "$destination/.git" || -f "$destination/.git" ]]; then
        echo "install: в $destination есть .git (файл или ссылка) — перенеси вручную и повтори" >&2
        return 1
    fi
    if [[ -d "$destination/.git" ]]; then
        clone_repository "$url" "$destination"
        return
    fi
    temporary="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-adopt.XXXXXX")"
    if ! retry "клон не прошёл" "$url" clone_once "$url" "$temporary"; then
        rm -rf "$temporary"
        echo "install: adopt не удался: $destination" >&2
        return 1
    fi
    tree_file="$temporary/tree"
    if ! git -C "$temporary" ls-tree -d -r --name-only -z HEAD > "$tree_file"; then
        rm -rf "$temporary"
        echo "install: не удалось прочитать дерево репо для adopt: $destination" >&2
        return 1
    fi
    while IFS= read -r -d '' repo_path; do
        if [[ -L "$destination/$repo_path" ]] ||
            [[ -e "$destination/$repo_path" && ! -d "$destination/$repo_path" ]]; then
            rm -rf "$temporary"
            echo "install: в $destination есть файл или ссылка по пути каталога репо: $repo_path — перенеси вручную и повтори" >&2
            return 1
        fi
    done < "$tree_file"
    rm -f "$tree_file"
    if ! rsync -a --ignore-existing "$temporary/" "$destination/"; then
        rm -rf "$temporary"
        rm -rf "$destination/.git"
        echo "install: adopt не удался: $destination" >&2
        return 1
    fi
    rm -rf "$temporary"
    echo "adopted: $destination"
    status_output="$(git -C "$destination" status --short 2>/dev/null)" || status_output=""
    if [[ -n "$status_output" ]]; then
        echo "adopt: локальные отличия от репо (не закоммичены)"
        printf '%s\n' "$status_output"
    fi
}

platform_preflight() { :; }
platform_git_setup() { :; }
platform_herdr_setup() { :; }
platform_configs() { :; }
platform_pi_runtime() { :; }
platform_projects_extra() { :; }
platform_after_unlock() { :; }
platform_after_steps() { :; }

load_platform() {
    if [[ -z "${DOTFILES_PLATFORM:-}" ]]; then
        case "$(uname -s)" in
            Linux) DOTFILES_PLATFORM=fedora ;;
            Darwin) DOTFILES_PLATFORM=macos ;;
            *)
                echo "install: не знаю платформу $(uname -s); задай DOTFILES_PLATFORM" >&2
                return 1
                ;;
        esac
    fi
    # shellcheck disable=SC2034
    PLATFORM_DIR="$REPOSITORY/platform/$DOTFILES_PLATFORM"
    [[ -f "$PLATFORM_DIR/lib.sh" ]] || {
        echo "install: нет $PLATFORM_DIR/lib.sh для платформы $DOTFILES_PLATFORM" >&2
        return 1
    }
    # shellcheck source=/dev/null
    source "$PLATFORM_DIR/lib.sh"
    declare -F require_platform >/dev/null || {
        echo "install: $PLATFORM_DIR/lib.sh не объявил require_platform" >&2
        return 1
    }
    declare -p STEP_ORDER >/dev/null 2>&1 || {
        echo "install: $PLATFORM_DIR/lib.sh не объявил STEP_ORDER" >&2
        return 1
    }
    declare -p FINISH_NOTES >/dev/null 2>&1 || {
        echo "install: $PLATFORM_DIR/lib.sh не объявил FINISH_NOTES" >&2
        return 1
    }
}
