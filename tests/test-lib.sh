#!/usr/bin/env bash
set -uo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

fixture_root="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-test-lib.XXXXXX")"
fixture_root="$(readlink -f "$fixture_root")"
trap 'rm -rf "$fixture_root"' EXIT

repo="$fixture_root/repo"
home_dir="$fixture_root/home"
stub_bin="$fixture_root/bin"
git_stub_log="$fixture_root/git-stub.log"
mkdir -p "$repo" "$home_dir" "$stub_bin"

printf 'zshrc\n' >"$repo/zshrc"
printf 'gitconfig\n' >"$repo/gitconfig"
printf 'gitconfig-v2\n' >"$repo/gitconfig-v2"

REPOSITORY="$repo"
LOCAL_BIN="$home_dir/.local/bin"
# shellcheck source=/dev/null
source "$repository_root/install/lib.sh"
REPOSITORY="$repo"

cat >"$stub_bin/git" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == "-C" ]] && shift 2
printf '%s\n' "$*" >>"$GIT_STUB_LOG"
case "$1" in
  pull)
    case "${GIT_STUB_MODE:-ok}" in
      dirty)
        printf 'error: Your local changes to the following files would be overwritten by merge\n'
        printf 'Please commit your changes or stash them before you merge.\n'
        exit 1
        ;;
      diverged)
        printf 'fatal: Not possible to fast-forward, aborting.\n'
        exit 1
        ;;
      other)
        printf 'fatal: unable to access: connection refused\n'
        exit 1
        ;;
    esac
    ;;
  remote)
    printf '%s\n' "${GIT_STUB_ORIGIN:-}"
    ;;
  clone)
    mkdir -p "${!#}/.git"
    ;;
esac
exit 0
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/sleep"
chmod +x "$stub_bin/git" "$stub_bin/sleep"

export PATH="$stub_bin:$PATH"
export GIT_STUB_LOG="$git_stub_log"
export GIT_STUB_MODE="ok" GIT_STUB_ORIGIN=""
: >"$git_stub_log"

case_index=0
failures=0

report() {
    local case_name="$1" passed="$2"
    (( ++case_index ))
    if (( passed )); then
        echo "ok $case_index $case_name"
    else
        echo "FAIL $case_index $case_name"
        (( ++failures ))
    fi
}

run_link_case() {
    local case_name="$1" source="$2" destination="$3" expected_rc="$4" expected_target="$5"
    local rc=0 actual_target="" passed=1
    link_config "$source" "$destination" >/dev/null 2>&1 || rc=$?
    [[ -L "$destination" ]] && actual_target="$(readlink -f "$destination")"
    (( rc == expected_rc )) || passed=0
    if [[ -n "$expected_target" ]]; then
        [[ "$actual_target" == "$(readlink -f "$expected_target")" ]] || passed=0
    fi
    report "$case_name" "$passed"
}

run_git_case() {
    local case_name="$1" mode="$2" expected_rc="$3" destination="$4"
    local out err rc=0 passed=1
    : >"$git_stub_log"
    export GIT_STUB_MODE="$mode"
    out="$(pull_once "$destination" 2>"$fixture_root/pull.err")" || rc=$?
    err="$(cat "$fixture_root/pull.err")"
    export GIT_STUB_MODE="ok"
    (( rc == expected_rc )) || passed=0
    case "$mode" in
      ok)
        [[ "$out" == *"updated:  $destination"* ]] || passed=0
        [[ -z "$err" ]] || passed=0
        ;;
      dirty)
        [[ -z "$out" ]] || passed=0
        [[ "$err" == *"pull пропущен"* ]] || passed=0
        ;;
      diverged)
        (( rc == RETRY_STOP )) || passed=0
        ;;
    esac
    report "$case_name" "$passed"
}

run_link_case "link_new_destination_linked" "$repo/zshrc" "$home_dir/.zshrc" 0 "$repo/zshrc"
ln -s "$fixture_root/nowhere" "$home_dir/.gitconfig"
run_link_case "link_dangling_symlink_replaced" "$repo/gitconfig" "$home_dir/.gitconfig" 0 "$repo/gitconfig"
run_link_case "link_own_symlink_retargeted" "$repo/gitconfig-v2" "$home_dir/.gitconfig" 0 "$repo/gitconfig-v2"
printf 'foreign\n' >"$fixture_root/foreign"
ln -s "$fixture_root/foreign" "$home_dir/.zprofile"
run_link_case "link_foreign_symlink_refused" "$repo/zprofile" "$home_dir/.zprofile" 1 "$fixture_root/foreign"
printf 'mine\n' >"$home_dir/.psqlrc"
run_link_case "link_real_file_refused" "$repo/zshrc" "$home_dir/.psqlrc" 1 ""
run_link_case "link_missing_source_refused" "$repo/absent" "$home_dir/.absent" 1 ""

pull_dir="$fixture_root/pull-repo"
mkdir -p "$pull_dir"
run_git_case "pull_once_success_reports_updated" ok 0 "$pull_dir"
run_git_case "pull_once_local_changes_skipped_with_zero" dirty 0 "$pull_dir"
run_git_case "pull_once_diverged_stops" diverged "$RETRY_STOP" "$pull_dir"

: >"$git_stub_log"
export GIT_STUB_MODE="other"
update_err="$(update_repository "$pull_dir" 2>&1 >/dev/null)"
update_rc=$?
export GIT_STUB_MODE="ok"
pull_attempts="$(grep -c '^pull' "$git_stub_log")"
update_passed=1
(( update_rc == 0 )) || update_passed=0
[[ "$update_err" == *"продолжаю с текущим состоянием"* ]] || update_passed=0
[[ "$pull_attempts" == 3 ]] || update_passed=0
report "update_repository_other_error_retries_then_continues" "$update_passed"

clone_dir="$fixture_root/existing-repo"
mkdir -p "$clone_dir/.git"
export GIT_STUB_ORIGIN="https://example.com/other.git"
clone_rc=0
clone_repository "https://example.com/app" "$clone_dir" >/dev/null 2>&1 || clone_rc=$?
export GIT_STUB_ORIGIN="https://example.com/app.git"
clone_passed=1
(( clone_rc == 1 )) || clone_passed=0
[[ -d "$clone_dir/.git" && ! -e "$clone_dir/app" ]] || clone_passed=0
report "clone_repository_foreign_origin_refused" "$clone_passed"

clone_dir="$fixture_root/fresh/app"
clone_rc=0
clone_repository "https://example.com/app.git" "$clone_dir" >/dev/null 2>&1 || clone_rc=$?
clone_passed=1
(( clone_rc == 0 )) || clone_passed=0
[[ -d "$clone_dir/.git" ]] || clone_passed=0
report "clone_repository_missing_directory_cloned" "$clone_passed"

echo "итог: $((case_index - failures))/$case_index кейсов ok, $failures FAIL"
(( failures == 0 )) || exit 1
