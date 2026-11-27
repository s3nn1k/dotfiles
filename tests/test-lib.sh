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
    if [[ "${GIT_STUB_FAIL_FIRST:-0}" == "1" ]]; then
      if [[ -f "$GIT_STUB_FAIL_MARK" ]]; then
        mkdir -p "${!#}/.git"
      else
        : >"$GIT_STUB_FAIL_MARK"
        exit 1
      fi
    else
      mkdir -p "${!#}/.git"
    fi
    ;;
  status)
    [[ -n "${GIT_STUB_STATUS:-}" ]] && printf '%s\n' "$GIT_STUB_STATUS"
    ;;
  ls-tree)
    if [[ "${GIT_STUB_LS_TREE_FAIL:-0}" == "1" ]]; then
      exit 1
    fi
    [[ -n "${GIT_STUB_TREE:-}" ]] && printf '%s\0' "$GIT_STUB_TREE"
    ;;
esac
exit 0
EOF
cat >"$stub_bin/rsync" <<'EOF'
#!/usr/bin/env bash
if [[ "${RSYNC_STUB_FAIL:-0}" == "1" ]]; then
  echo "rsync: stub failure" >&2
  exit 1
fi
exec /usr/bin/rsync "$@"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/sleep"
chmod +x "$stub_bin/git" "$stub_bin/rsync" "$stub_bin/sleep"
export GIT_STUB_FAIL_MARK="$fixture_root/clone-fail-mark"

ORIGINAL_PATH="$PATH"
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

legacy_dir="$fixture_root/dotfiles-fedora"
mkdir -p "$legacy_dir"
printf 'legacy\n' >"$legacy_dir/gitconfig"
ln -s "$legacy_dir/gitconfig" "$home_dir/.legacy-gitconfig"
LEGACY_LINK_PATTERN='*/dotfiles-fedora/*'
legacy_link_rc=0
link_config "$repo/gitconfig-v2" "$home_dir/.legacy-gitconfig" >/dev/null 2>&1 || legacy_link_rc=$?
legacy_link_passed=1
(( legacy_link_rc == 0 )) || legacy_link_passed=0
[[ "$(readlink -f "$home_dir/.legacy-gitconfig")" == "$repo/gitconfig-v2" ]] || legacy_link_passed=0
report "link_legacy_symlink_retargeted_by_default_pattern" "$legacy_link_passed"

ln -s "$legacy_dir/gitconfig" "$home_dir/.legacy-zshrc"
legacy_nopattern_rc=0
LEGACY_LINK_PATTERN=
link_config "$repo/zshrc" "$home_dir/.legacy-zshrc" >/dev/null 2>&1 || legacy_nopattern_rc=$?
legacy_nopattern_passed=1
(( legacy_nopattern_rc == 1 )) || legacy_nopattern_passed=0
[[ "$(readlink "$home_dir/.legacy-zshrc")" == "$legacy_dir/gitconfig" ]] || legacy_nopattern_passed=0
report "link_legacy_symlink_refused_without_pattern" "$legacy_nopattern_passed"
unset LEGACY_LINK_PATTERN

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


monorepo="$fixture_root/monorepo"
mkdir -p "$monorepo/scripts" "$monorepo/install" "$monorepo/platform/test"
cp "$repository_root/install/lib.sh" "$monorepo/install/lib.sh"
cp "$repository_root/scripts/install.sh" "$monorepo/scripts/install.sh"

cat >"$monorepo/platform/test/lib.sh" <<'EOF'
# shellcheck shell=bash
STEP_ORDER=(alpha beta)
STEPS_TAKING_ARGS=(beta)
FINISH_NOTES=("note-one" "note-two")
require_platform() { :; }
platform_preflight() { :; }
platform_after_unlock() { :; }
platform_after_steps() { printf 'after-steps\n'; }
EOF

cat >"$monorepo/install/steps.sh" <<'EOF'
# shellcheck shell=bash
run_alpha() { printf 'alpha-run\n'; }
run_beta() { printf 'beta-run %s\n' "$*"; }
EOF

mkdir -p "$monorepo/platform/nolib"
mkdir -p "$monorepo/platform/nostep" "$monorepo/platform/nohook"
printf '# shellcheck shell=bash\nrequire_platform() { :; }\n' >"$monorepo/platform/nostep/lib.sh"
cat >"$monorepo/platform/nohook/lib.sh" <<'EOF'
# shellcheck shell=bash
STEP_ORDER=(alpha beta)
FINISH_NOTES=()
EOF

export FIXTURE_MONOREPO="$monorepo"

run_source_case() {
    local case_name="$1" expected_rc="$2" expected_stderr="$3" script="$4"
    local rc=0 err passed=1
    err="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash -c "$script" 2>&1 >/dev/null)" || rc=$?
    (( rc == expected_rc )) || passed=0
    [[ "$err" == *"$expected_stderr"* ]] || passed=0
    report "$case_name" "$passed"
}

run_source_case "load_platform_test_platform_loads_contract" 0 "" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    load_platform
    [[ "$PLATFORM_DIR" == "$FIXTURE_MONOREPO/platform/test" ]] || exit 9
    declare -F require_platform >/dev/null || exit 9
    declare -F platform_preflight >/dev/null || exit 9
    declare -p STEP_ORDER >/dev/null 2>&1 || exit 9
    declare -p FINISH_NOTES >/dev/null 2>&1 || exit 9
'
run_source_case "load_platform_missing_lib_fails" 1 "нет $monorepo/platform/nolib/lib.sh" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    DOTFILES_PLATFORM=nolib load_platform
'
run_source_case "load_platform_lib_without_step_order_fails" 1 "не объявил STEP_ORDER" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    DOTFILES_PLATFORM=nostep load_platform
'
run_source_case "load_platform_lib_without_require_platform_fails" 1 "не объявил require_platform" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    DOTFILES_PLATFORM=nohook load_platform
'

uname_stub="$fixture_root/uname-stub"
mkdir -p "$uname_stub"
printf '#!/usr/bin/env bash\necho Plan9\n' >"$uname_stub/uname"
chmod +x "$uname_stub/uname"
unknown_err="$(HOME="$home_dir" PATH="$uname_stub:$PATH" bash -c '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    load_platform
' 2>&1 >/dev/null)" && unknown_rc=0 || unknown_rc=$?
unknown_passed=1
(( unknown_rc == 1 )) || unknown_passed=0
[[ "$unknown_err" == *"не знаю платформу Plan9"* ]] || unknown_passed=0
report "load_platform_unknown_platform_via_uname_fails" "$unknown_passed"

list_out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" --list 2>/dev/null)" && list_rc=0 || list_rc=$?
list_passed=1
(( list_rc == 0 )) || list_passed=0
[[ "$list_out" == $'alpha\nbeta' ]] || list_passed=0
report "install_list_prints_step_order" "$list_passed"

run_install_case() {
    local case_name="$1" expected_rc="$2" expected_stdout="$3" expected_stderr="$4"
    shift 4
    local out err rc=0 passed=1
    out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" "$@" 2>"$fixture_root/install.err")" || rc=$?
    err="$(cat "$fixture_root/install.err")"
    (( rc == expected_rc )) || passed=0
    [[ "$out" == *"$expected_stdout"* ]] || passed=0
    [[ "$err" == *"$expected_stderr"* ]] || passed=0
    report "$case_name" "$passed"
}

run_install_case "install_unknown_step_exits_two" 2 "" "неизвестный шаг: bogus" bogus
run_install_case "install_args_to_step_without_allowlist_refused" 2 "" "шаг alpha не принимает аргументы: --whatever" alpha --whatever
run_install_case "install_args_reach_allowed_step" 0 "beta-run --whatever" "" beta --whatever
run_install_case "install_step_after_args_refused" 2 "" "не может быть вторым шагом" beta --whatever alpha

full_out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" 2>"$fixture_root/install.err")" && full_rc=0 || full_rc=$?
full_passed=1
(( full_rc == 0 )) || full_passed=0
[[ "$full_out" == *"alpha-run"* && "$full_out" == *"beta-run"* ]] || full_passed=0
[[ "$full_out" == *"note-one"* && "$full_out" == *"note-two"* ]] || full_passed=0
[[ "$full_out" == *"Секреты:"* ]] || full_passed=0
[[ "$full_out" == *"after-steps"* ]] || full_passed=0
report "install_full_run_executes_steps_and_finish_notes" "$full_passed"

partial_out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" alpha 2>/dev/null)" && partial_rc=0 || partial_rc=$?
partial_passed=1
(( partial_rc == 0 )) || partial_passed=0
[[ "$partial_out" == *"alpha-run"* ]] || partial_passed=0
[[ "$partial_out" != *"after-steps"* ]] || partial_passed=0
report "install_partial_run_skips_after_steps_hook" "$partial_passed"

credentials_repo="$home_dir/credentials"
mkdir -p "$credentials_repo/scripts" "$credentials_repo/install" "$credentials_repo/platform/test" \
    "$credentials_repo/.git/git-crypt/keys" "$credentials_repo/git"
cp "$repository_root/scripts/unlock-gitcrypt.sh" "$credentials_repo/scripts/"
cp "$repository_root/install/lib.sh" "$credentials_repo/install/"
cp "$monorepo/platform/test/lib.sh" "$credentials_repo/platform/test/"
printf '#!/usr/bin/env bash\n' >"$credentials_repo/scripts/git-crypt-repo.sh"
chmod +x "$credentials_repo/scripts/git-crypt-repo.sh"
printf 'plain\n' >"$credentials_repo/git/gitconfig"

cat >"$stub_bin/make" <<'EOF'
#!/usr/bin/env bash
target=""
for arg in "$@"; do target="$arg"; done
if [[ "$target" == "unlock" && "${MAKE_STUB_UNLOCK_FAIL:-0}" == "1" ]]; then
    exit 1
fi
exit 0
EOF
chmod +x "$stub_bin/make"
unlock_stub_bin="$fixture_root/unlock-bin"
mkdir -p "$unlock_stub_bin"
cp "$stub_bin/make" "$unlock_stub_bin/make"
unlock_path="$unlock_stub_bin:$ORIGINAL_PATH"

run_unlock_case() {
    local case_name="$1" expected_rc="$2" expected_stderr="$3" key_present="$4"
    local rc=0 err passed=1
    if [[ "$key_present" == true ]]; then
        printf 'stale\n' >"$credentials_repo/.git/git-crypt/keys/default"
    else
        rm -f "$credentials_repo/.git/git-crypt/keys/default"
    fi
    err="$(printf 'ключ\n' | HOME="$home_dir" PATH="$unlock_path" DOTFILES_PLATFORM=test MAKE_STUB_UNLOCK_FAIL=1 \
        bash "$credentials_repo/scripts/unlock-gitcrypt.sh" 2>&1 >/dev/null)" || rc=$?
    (( rc == expected_rc )) || passed=0
    [[ "$err" == *"$expected_stderr"* ]] || passed=0
    if [[ "$key_present" == true ]]; then
        [[ -f "$credentials_repo/.git/git-crypt/keys/default" ]] || passed=0
    else
        [[ ! -e "$credentials_repo/.git/git-crypt/keys/default" ]] || passed=0
    fi
    report "$case_name" "$passed"
}

run_unlock_case "unlock_failure_without_key_removes_stale_key" 1 "key not installed" false
run_unlock_case "unlock_failure_with_preinstalled_key_keeps_key" 1 "ключ уже был установлен" true

unlock_rc=0
printf 'ключ\n' | HOME="$home_dir" PATH="$unlock_path" DOTFILES_PLATFORM=test bash "$credentials_repo/scripts/unlock-gitcrypt.sh" >/dev/null 2>&1 || unlock_rc=$?
unlock_passed=1
(( unlock_rc == 0 )) || unlock_passed=0
report "unlock_success_path_with_stubbed_make" "$unlock_passed"

PATH="$ORIGINAL_PATH" git init -q "$credentials_repo" 2>/dev/null
PATH="$ORIGINAL_PATH" git -C "$credentials_repo" config core.hooksPath "$fixture_root/legacy-hooks"
legacy_hooks_rc=0
printf 'ключ\n' | HOME="$home_dir" PATH="$unlock_path" DOTFILES_PLATFORM=test bash "$credentials_repo/scripts/unlock-gitcrypt.sh" >/dev/null 2>&1 || legacy_hooks_rc=$?
legacy_hooks_passed=1
(( legacy_hooks_rc == 0 )) || legacy_hooks_passed=0
[[ -z "$(PATH="$ORIGINAL_PATH" git -C "$credentials_repo" config --get core.hooksPath 2>/dev/null || true)" ]] || legacy_hooks_passed=0
report "unlock_drops_legacy_hooks_path_outside_credentials" "$legacy_hooks_passed"

PATH="$ORIGINAL_PATH" git -C "$credentials_repo" config core.hooksPath hooks
own_hooks_rc=0
printf 'ключ\n' | HOME="$home_dir" PATH="$unlock_path" DOTFILES_PLATFORM=test bash "$credentials_repo/scripts/unlock-gitcrypt.sh" >/dev/null 2>&1 || own_hooks_rc=$?
own_hooks_passed=1
(( own_hooks_rc == 0 )) || own_hooks_passed=0
[[ "$(PATH="$ORIGINAL_PATH" git -C "$credentials_repo" config --get core.hooksPath)" == hooks ]] || own_hooks_passed=0
report "unlock_keeps_repository_relative_hooks_path" "$own_hooks_passed"


# shellcheck source=/dev/null
source "$repository_root/platform/macos/lib.sh"

run_seed_case() {
    local case_name="$1" destination="$2" expected_rc="$3" expected_regular="$4" expected_pattern="$5"
    local out rc=0 passed=1
    out="$(HOME="$home_dir" seed_file zshrc "$destination" "$expected_pattern" 2>"$fixture_root/seed.err")" || rc=$?
    (( rc == expected_rc )) || passed=0
    if [[ "$expected_regular" == true ]]; then
        [[ -f "$home_dir/$destination" && ! -L "$home_dir/$destination" ]] || passed=0
        [[ "$(cat "$home_dir/$destination")" == "zshrc" ]] || passed=0
    fi
    [[ "$(cat "$fixture_root/seed.err")" == *"$6"* ]] || passed=0
    report "$case_name" "$passed"
}

mkdir -p "$home_dir/seed"
ln -s "$fixture_root/nowhere" "$home_dir/seed/dangling.ini"
run_seed_case "seed_dangling_symlink_replaced_by_copy" "seed/dangling.ini" 0 true "" ""

mkdir -p "$fixture_root/dotfiles-mac"
printf 'legacy\n' >"$fixture_root/dotfiles-mac/keepassxc.ini"
ln -s "$fixture_root/dotfiles-mac/keepassxc.ini" "$home_dir/seed/legacy.ini"
run_seed_case "seed_legacy_link_replaced_by_pattern" "seed/legacy.ini" 0 true "*/dotfiles-mac/*" ""

ln -s "$fixture_root/dotfiles-mac/keepassxc.ini" "$home_dir/seed/legacy-default.ini"
run_seed_case "seed_legacy_link_replaced_by_default_pattern" "seed/legacy-default.ini" 0 true "" ""

ln -s "$fixture_root/dotfiles-mac/keepassxc.ini" "$home_dir/seed/legacy-nopattern.ini"
seed_nopattern_rc=0
HOME="$home_dir" LEGACY_LINK_PATTERN= seed_file zshrc seed/legacy-nopattern.ini >/dev/null 2>&1 || seed_nopattern_rc=$?
seed_nopattern_passed=1
(( seed_nopattern_rc == 1 )) || seed_nopattern_passed=0
[[ -L "$home_dir/seed/legacy-nopattern.ini" && "$(readlink "$home_dir/seed/legacy-nopattern.ini")" == "$fixture_root/dotfiles-mac/keepassxc.ini" ]] || seed_nopattern_passed=0
report "seed_legacy_link_refused_without_pattern" "$seed_nopattern_passed"

ln -s "$fixture_root/foreign" "$home_dir/seed/foreign.ini"
run_seed_case "seed_foreign_symlink_refused" "seed/foreign.ini" 1 false "" ""
[[ -L "$home_dir/seed/foreign.ini" && "$(readlink "$home_dir/seed/foreign.ini")" == "$fixture_root/foreign" ]] \
    || report "seed_foreign_symlink_untouched" 0
foreign_err="$(cat "$fixture_root/seed.err")"
[[ "$foreign_err" == *"не наш симлинк"* ]] || report "seed_foreign_symlink_message" 0

ln -s "$fixture_root/foreign" "$home_dir/seed/foreign-pattern.ini"
run_seed_case "seed_nonmatching_pattern_refused" "seed/foreign-pattern.ini" 1 false "*/dotfiles-mac/*" ""

printf 'original\n' >"$home_dir/seed/real.ini"
run_seed_case "seed_real_file_preserved" "seed/real.ini" 0 false "" ""
[[ "$(cat "$home_dir/seed/real.ini")" == "original" ]] || report "seed_real_file_content_kept" 0

seed_rc=0
seed_out="$(HOME="$home_dir" seed_file absent-file seed/absent.ini 2>"$fixture_root/seed.err")" || seed_rc=$?
seed_passed=1
(( seed_rc == 1 )) || seed_passed=0
[[ "$(cat "$fixture_root/seed.err")" == *"нет источника"* ]] || seed_passed=0
[[ ! -e "$home_dir/seed/absent.ini" ]] || seed_passed=0
report "seed_missing_source_refused" "$seed_passed"

adopt_state_dir="$fixture_root/adopt-state"
mkdir -p "$adopt_state_dir"
printf 'state\n' >"$adopt_state_dir/auth.json"
adopt_out="$(HOME="$home_dir" adopt_clone https://example.com/pi "$adopt_state_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
[[ -d "$adopt_state_dir/.git" ]] || adopt_passed=0
[[ "$(cat "$adopt_state_dir/auth.json")" == "state" ]] || adopt_passed=0
[[ "$adopt_out" == *"adopted: $adopt_state_dir"* ]] || adopt_passed=0
report "adopt_clone_state_dir_without_git_adopted" "$adopt_passed"

adopt_repo_dir="$fixture_root/adopt-repo"
mkdir -p "$adopt_repo_dir/.git"
printf 'state\n' >"$adopt_repo_dir/auth.json"
export GIT_STUB_ORIGIN="https://example.com/pi.git"
adopt_out="$(HOME="$home_dir" adopt_clone https://example.com/pi "$adopt_repo_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
export GIT_STUB_ORIGIN=""
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
[[ "$adopt_out" != *"adopted:"* ]] || adopt_passed=0
[[ "$(cat "$adopt_repo_dir/auth.json")" == "state" ]] || adopt_passed=0
report "adopt_clone_existing_repo_delegates_without_adopt" "$adopt_passed"

adopt_fresh_dir="$fixture_root/adopt-fresh/nested"
adopt_out="$(HOME="$home_dir" adopt_clone https://example.com/pi "$adopt_fresh_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
[[ -d "$adopt_fresh_dir/.git" ]] || adopt_passed=0
[[ "$adopt_out" != *"adopted:"* ]] || adopt_passed=0
report "adopt_clone_absent_directory_clones_normally" "$adopt_passed"


adopt_tmp="$fixture_root/tmp"
mkdir -p "$adopt_tmp"

adopt_modified_dir="$fixture_root/adopt-modified"
mkdir -p "$adopt_modified_dir"
printf 'local\n' >"$adopt_modified_dir/config.json"
export GIT_STUB_STATUS=" M config.json"
adopt_out="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_modified_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
export GIT_STUB_STATUS=""
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
[[ "$(cat "$adopt_modified_dir/config.json")" == "local" ]] || adopt_passed=0
[[ "$adopt_out" == *"adopt: локальные отличия от репо (не закоммичены)"* ]] || adopt_passed=0
[[ "$adopt_out" == *" M config.json"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_modified_file_kept_and_reported" "$adopt_passed"

adopt_link_dir="$fixture_root/adopt-link"
mkdir -p "$adopt_link_dir"
printf 'target\n' >"$fixture_root/link-target.txt"
ln -s "$fixture_root/link-target.txt" "$adopt_link_dir/data.ini"
adopt_out="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_link_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
[[ -L "$adopt_link_dir/data.ini" ]] || adopt_passed=0
[[ "$(readlink "$adopt_link_dir/data.ini")" == "$fixture_root/link-target.txt" ]] || adopt_passed=0
[[ "$(cat "$fixture_root/link-target.txt")" == "target" ]] || adopt_passed=0
report "adopt_clone_symlink_kept_and_target_intact" "$adopt_passed"

adopt_fail_dir="$fixture_root/adopt-fail"
mkdir -p "$adopt_fail_dir"
printf 'state\n' >"$adopt_fail_dir/auth.json"
adopt_err="$(RSYNC_STUB_FAIL=1 HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_fail_dir" 2>&1 >/dev/null)" && adopt_rc=0 || adopt_rc=$?
adopt_passed=1
(( adopt_rc == 1 )) || adopt_passed=0
[[ ! -e "$adopt_fail_dir/.git" ]] || adopt_passed=0
[[ "$(cat "$adopt_fail_dir/auth.json")" == "state" ]] || adopt_passed=0
[[ "$adopt_err" == *"adopt не удался: $adopt_fail_dir"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_rsync_failure_cleans_and_fails" "$adopt_passed"

adopt_conflict_dir="$fixture_root/adopt-conflict-dir"
mkdir -p "$adopt_conflict_dir"
printf 'state\n' >"$adopt_conflict_dir/extensions"
export GIT_STUB_TREE="extensions"
adopt_err="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_conflict_dir" 2>&1 >/dev/null)" && adopt_rc=0 || adopt_rc=$?
unset GIT_STUB_TREE
adopt_passed=1
(( adopt_rc == 1 )) || adopt_passed=0
[[ ! -e "$adopt_conflict_dir/.git" ]] || adopt_passed=0
[[ "$(ls -A "$adopt_conflict_dir")" == "extensions" ]] || adopt_passed=0
[[ "$(cat "$adopt_conflict_dir/extensions")" == "state" ]] || adopt_passed=0
[[ "$adopt_err" == *"есть файл или ссылка по пути каталога репо: extensions"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_file_at_repo_dir_path_refused" "$adopt_passed"

adopt_conflict_link_dir="$fixture_root/adopt-conflict-link"
mkdir -p "$adopt_conflict_link_dir" "$fixture_root/real-extensions"
ln -s "$fixture_root/real-extensions" "$adopt_conflict_link_dir/extensions"
export GIT_STUB_TREE="extensions"
adopt_err="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_conflict_link_dir" 2>&1 >/dev/null)" && adopt_rc=0 || adopt_rc=$?
unset GIT_STUB_TREE
adopt_passed=1
(( adopt_rc == 1 )) || adopt_passed=0
[[ -L "$adopt_conflict_link_dir/extensions" ]] || adopt_passed=0
[[ "$(readlink "$adopt_conflict_link_dir/extensions")" == "$fixture_root/real-extensions" ]] || adopt_passed=0
[[ "$adopt_err" == *"есть файл или ссылка по пути каталога репо: extensions"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_symlink_at_repo_dir_path_refused" "$adopt_passed"

adopt_ls_tree_fail_dir="$fixture_root/adopt-lstree-fail"
mkdir -p "$adopt_ls_tree_fail_dir"
printf 'state\n' >"$adopt_ls_tree_fail_dir/auth.json"
export GIT_STUB_LS_TREE_FAIL="1"
adopt_err="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_ls_tree_fail_dir" 2>&1 >/dev/null)" && adopt_rc=0 || adopt_rc=$?
unset GIT_STUB_LS_TREE_FAIL
adopt_passed=1
(( adopt_rc == 1 )) || adopt_passed=0
[[ ! -e "$adopt_ls_tree_fail_dir/.git" ]] || adopt_passed=0
[[ "$(cat "$adopt_ls_tree_fail_dir/auth.json")" == "state" ]] || adopt_passed=0
[[ "$adopt_err" == *"не удалось прочитать дерево репо"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_ls_tree_failure_refused" "$adopt_passed"

adopt_git_file_dir="$fixture_root/adopt-gitfile"
mkdir -p "$adopt_git_file_dir"
printf 'gitdir: elsewhere\n' >"$adopt_git_file_dir/.git"
printf 'state\n' >"$adopt_git_file_dir/auth.json"
adopt_err="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_git_file_dir" 2>&1 >/dev/null)" && adopt_rc=0 || adopt_rc=$?
adopt_passed=1
(( adopt_rc == 1 )) || adopt_passed=0
[[ "$(cat "$adopt_git_file_dir/.git")" == "gitdir: elsewhere" ]] || adopt_passed=0
[[ "$(ls -A "$adopt_git_file_dir")" == $'.git\nauth.json' ]] || adopt_passed=0
[[ "$adopt_err" == *"перенеси вручную"* ]] || adopt_passed=0
[[ -z "$(ls -d "$adopt_tmp"/dotfiles-adopt.* 2>/dev/null || true)" ]] || adopt_passed=0
report "adopt_clone_git_file_refused" "$adopt_passed"

: >"$git_stub_log"
export GIT_STUB_FAIL_FIRST="1"
adopt_retry_dir="$fixture_root/adopt-retry"
mkdir -p "$adopt_retry_dir"
printf 'state\n' >"$adopt_retry_dir/auth.json"
adopt_out="$(HOME="$home_dir" TMPDIR="$adopt_tmp" adopt_clone https://example.com/pi "$adopt_retry_dir" 2>/dev/null)" && adopt_rc=0 || adopt_rc=$?
export GIT_STUB_FAIL_FIRST="0"
clone_attempts="$(grep -c '^clone' "$git_stub_log")"
adopt_passed=1
(( adopt_rc == 0 )) || adopt_passed=0
(( clone_attempts == 2 )) || adopt_passed=0
[[ -d "$adopt_retry_dir/.git" ]] || adopt_passed=0
[[ "$(cat "$adopt_retry_dir/auth.json")" == "state" ]] || adopt_passed=0
[[ "$adopt_out" == *"adopted: $adopt_retry_dir"* ]] || adopt_passed=0
report "adopt_clone_survives_single_clone_failure_via_retry" "$adopt_passed"


# shellcheck source=/dev/null
source "$repository_root/platform/fedora/lib.sh"

cache_dir="$fixture_root/prune-cache"
mkdir -p "$cache_dir/extracted/nested"
printf 'keep\n' >"$cache_dir/registered"
printf 'drop\n' >"$cache_dir/foreign"
printf 'drop\n' >"$cache_dir/extracted/nested/file"
CACHE="$cache_dir"
CACHE_FILES=("$cache_dir/registered")
prune_rc=0
( set -e; prune_cache ) >/dev/null 2>&1 || prune_rc=$?
prune_passed=1
(( prune_rc == 0 )) || prune_passed=0
[[ -f "$cache_dir/registered" ]] || prune_passed=0
[[ ! -e "$cache_dir/foreign" && ! -e "$cache_dir/extracted" ]] || prune_passed=0
report "prune_cache_removes_unregistered_files_and_dirs" "$prune_passed"

download_cache="$fixture_root/download-cache"
mkdir -p "$download_cache"
printf '#!/usr/bin/env bash\nout=""\nwhile (($#)); do\n  case "$1" in\n    --output) out="$2"; shift 2 ;;\n    *) shift ;;\n  esac\ndone\nprintf "payload\\n" >"$out"\n' >"$stub_bin/curl"
chmod +x "$stub_bin/curl"
payload_checksum="$(printf 'payload\n' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
CACHE="$download_cache"
CACHE_FILES=()
download_rc=0
download "https://example.com/artifact" "$payload_checksum" "$download_cache/artifact" >/dev/null 2>&1 || download_rc=$?
download_passed=1
(( download_rc == 0 )) || download_passed=0
[[ -f "$download_cache/artifact" ]] || download_passed=0
[[ "${CACHE_FILES[*]}" == "$download_cache/artifact" ]] || download_passed=0
report "download_registers_destination_in_cache_files" "$download_passed"

echo "итог: $((case_index - failures))/$case_index кейсов ok, $failures FAIL"
(( failures == 0 )) || exit 1
