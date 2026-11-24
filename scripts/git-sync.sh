#!/usr/bin/env bash
set -euo pipefail

NETWORK_PROBE_URL="https://github.com/s3nn1k/dotfiles-fedora.git"
NETWORK_PROBE_ATTEMPTS=6
NETWORK_PROBE_PAUSE_SECONDS=10
GIT_ATTEMPTS=3
GIT_ATTEMPT_PAUSE_SECONDS=5
GIT_ATTEMPT_TIMEOUT_SECONDS=60
GIT_KILL_GRACE_SECONDS=5
NOTIFY_TIMEOUT_SECONDS=5

FIXED_REPOSITORIES=(
    "$HOME/dotfiles-fedora"
    "$HOME/credentials"
    "$HOME/vaults/personal"
    "$HOME/vaults/work"
    "$HOME/vaults/share"
    "$HOME/.pi/agent"
    "$HOME/.config/nvim"
    "$HOME/pi-sandbox-fedora"
)

SCAN_DIRECTORIES=(
    "$HOME/projects/personal"
    "$HOME/projects/work"
)

repositories=()
updated_repositories=()
pushed_repositories=()

repository_name() {
    printf '%s\n' "${1#"$HOME"/}"
}

join_commas() {
    local joined
    printf -v joined '%s, ' "$@"
    printf '%s\n' "${joined%, }"
}

notify() {
    local urgency="$1" title="$2" body="$3"
    timeout "$NOTIFY_TIMEOUT_SECONDS" notify-send --app-name=git-sync --urgency="$urgency" "$title" "$body" || true
}

notify_repository_error() {
    local repository="$1" reason="$2"
    notify critical "git-sync: $(repository_name "$repository")" "$reason"
}

git_with_retry() {
    local repository="$1" attempt
    shift
    for ((attempt = 1; attempt <= GIT_ATTEMPTS; attempt++)); do
        if timeout --kill-after="$GIT_KILL_GRACE_SECONDS" "$GIT_ATTEMPT_TIMEOUT_SECONDS" \
            git -C "$repository" "$@"; then
            return 0
        fi
        echo "git-sync: $(repository_name "$repository"): git $* — попытка $attempt не прошла" >&2
        if (( attempt < GIT_ATTEMPTS )); then
            sleep "$GIT_ATTEMPT_PAUSE_SECONDS"
        fi
    done
    return 1
}

sync_repository() {
    local repository="$1" behind_count ahead_count tracked_changes
    [[ -e "$repository/.git" ]] || return 0
    git -C "$repository" symbolic-ref -q HEAD >/dev/null || return 0
    if ! git_with_retry "$repository" fetch --prune; then
        notify_repository_error "$repository" "fetch не прошёл"
        return 1
    fi
    git -C "$repository" rev-parse -q --verify '@{upstream}' >/dev/null || return 0
    behind_count="$(git -C "$repository" rev-list --count 'HEAD..@{u}')" ||
        { notify_repository_error "$repository" "подсчёт ahead/behind или status не прошёл"; return 1; }
    ahead_count="$(git -C "$repository" rev-list --count '@{u}..HEAD')" ||
        { notify_repository_error "$repository" "подсчёт ahead/behind или status не прошёл"; return 1; }
    tracked_changes="$(git -C "$repository" status --porcelain --untracked-files=no)" ||
        { notify_repository_error "$repository" "подсчёт ahead/behind или status не прошёл"; return 1; }
    if (( behind_count > 0 && ahead_count > 0 )); then
        notify_repository_error "$repository" "разошлось с upstream — разреши руками"
        return 1
    fi
    if (( behind_count > 0 )) && [[ -z "$tracked_changes" ]]; then
        if ! git_with_retry "$repository" pull --ff-only; then
            notify_repository_error "$repository" "pull не прошёл"
            return 1
        fi
        updated_repositories+=("$(repository_name "$repository")")
    fi
    if (( ahead_count > 0 )); then
        if ! git_with_retry "$repository" push; then
            notify_repository_error "$repository" "push не прошёл"
            return 1
        fi
        pushed_repositories+=("$(repository_name "$repository")")
    fi
    return 0
}

collect_fixed_repositories() {
    local directory
    for directory in "${FIXED_REPOSITORIES[@]}"; do
        if [[ -e "$directory" ]]; then
            repositories+=("$directory")
        else
            echo "git-sync: пропускаю, нет пути $directory" >&2
        fi
    done
}

collect_scan_directory_repositories() {
    local scan_directory="$1" entry
    [[ -d "$scan_directory" ]] || return 0
    if [[ -e "$scan_directory/.git" ]]; then
        repositories+=("$scan_directory")
    fi
    for entry in "$scan_directory"/*; do
        if [[ -d "$entry" && -e "$entry/.git" ]]; then
            repositories+=("$entry")
        fi
    done
}

collect_repositories() {
    collect_fixed_repositories
    local scan_directory
    for scan_directory in "${SCAN_DIRECTORIES[@]}"; do
        collect_scan_directory_repositories "$scan_directory"
    done
}

acquire_run_lock() {
    exec 9>"${XDG_RUNTIME_DIR:-/tmp}/git-sync.lock"
    flock -n 9
}

network_is_reachable() {
    local attempt
    for ((attempt = 1; attempt <= NETWORK_PROBE_ATTEMPTS; attempt++)); do
        if timeout "$GIT_ATTEMPT_TIMEOUT_SECONDS" \
            git ls-remote --quiet "$NETWORK_PROBE_URL" HEAD >/dev/null 2>&1; then
            return 0
        fi
        if (( attempt < NETWORK_PROBE_ATTEMPTS )); then
            sleep "$NETWORK_PROBE_PAUSE_SECONDS"
        fi
    done
    return 1
}

notify_run_summary() {
    local updated_count=${#updated_repositories[@]} pushed_count=${#pushed_repositories[@]}
    if (( updated_count > 0 )); then
        notify normal "git-sync" "Обновлено ($updated_count): $(join_commas "${updated_repositories[@]}")"
    fi
    if (( pushed_count > 0 )); then
        notify normal "git-sync" "Отправлено ($pushed_count): $(join_commas "${pushed_repositories[@]}")"
    fi
}

main() {
    export GIT_TERMINAL_PROMPT=0
    acquire_run_lock || exit 0
    if ! network_is_reachable; then
        echo "git-sync: сеть недоступна, прогон пропущен" >&2
        exit 0
    fi
    collect_repositories
    local repository had_failures=0
    for repository in "${repositories[@]}"; do
        sync_repository "$repository" || had_failures=1
    done
    notify_run_summary
    exit "$had_failures"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main
fi
