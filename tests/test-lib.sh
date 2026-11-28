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
go_stub_log="$fixture_root/go-stub.log"
mkdir -p "$repo" "$home_dir" "$stub_bin"

printf 'zshrc\n' >"$repo/zshrc"
printf 'gitconfig\n' >"$repo/gitconfig"
printf 'gitconfig-v2\n' >"$repo/gitconfig-v2"

# shellcheck disable=SC2034
LOCAL_BIN="$home_dir/.local/bin"
# shellcheck source=/dev/null
source "$repository_root/install/lib.sh"
# shellcheck disable=SC2034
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
    mkdir -p "${!#}/.git" "${!#}/scripts"
    printf '#!/usr/bin/env bash\n: >"$HOME/pi-sandbox-installed.marker"\n' >"${!#}/scripts/install.sh"
    ;;
esac
exit 0
EOF
cat >"$stub_bin/go" <<'EOF'
#!/usr/bin/env bash
printf 'GOTOOLCHAIN=%s GOBIN=%s %s\n' "${GOTOOLCHAIN:-unset}" "${GOBIN:-unset}" "$*" >>"$GO_STUB_LOG"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/sleep"
chmod +x "$stub_bin/git" "$stub_bin/go" "$stub_bin/sleep"

export PATH="$stub_bin:$PATH"
export GIT_STUB_LOG="$git_stub_log"
export GO_STUB_LOG="$go_stub_log"
export GIT_STUB_MODE="ok" GIT_STUB_ORIGIN=""
: >"$git_stub_log"
: >"$go_stub_log"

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

clone_dir="$fixture_root/not-a-clone"
mkdir -p "$clone_dir"
clone_err="$(clone_repository "https://example.com/app.git" "$clone_dir" 2>&1 >/dev/null)" && clone_rc=0 || clone_rc=$?
clone_passed=1
(( clone_rc == 1 )) || clone_passed=0
[[ "$clone_err" == *"$clone_dir — не клон (нет .git); перенеси или удали каталог и повтори"* ]] || clone_passed=0
[[ -z "$(ls -A "$clone_dir")" ]] || clone_passed=0
report "clone_repository_directory_without_git_refused" "$clone_passed"

: >"$go_stub_log"
install_go_tools >/dev/null 2>&1
go_passed=1
for tool in "${GO_TOOLS[@]}"; do
    grep -qx "GOTOOLCHAIN=auto GOBIN=$LOCAL_BIN install $tool@latest" "$go_stub_log" || go_passed=0
done
report "install_go_tools_installs_each_tool_with_auto_toolchain_and_local_bin" "$go_passed"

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

# shellcheck disable=SC2016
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
# shellcheck disable=SC2016
run_source_case "load_platform_missing_lib_fails" 1 "нет $monorepo/platform/nolib/lib.sh" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    DOTFILES_PLATFORM=nolib load_platform
'
# shellcheck disable=SC2016
run_source_case "load_platform_lib_without_step_order_fails" 1 "не объявил STEP_ORDER" '
    set -euo pipefail
    source "$FIXTURE_MONOREPO/install/lib.sh"
    DOTFILES_PLATFORM=nostep load_platform
'
# shellcheck disable=SC2016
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
[[ "$full_out" != *"Секреты"* ]] || full_passed=0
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
mkdir -p "$credentials_repo/hooks"
printf '#!/usr/bin/env bash\n' >"$credentials_repo/hooks/pre-commit.sh"
chmod 755 "$credentials_repo/hooks/pre-commit.sh"
printf 'notes\n' >"$credentials_repo/hooks/README.txt"
chmod 644 "$credentials_repo/hooks/README.txt"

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

run_unlock_case() {
    local case_name="$1" expected_rc="$2" expected_stderr="$3" key_present="$4"
    local rc=0 err passed=1
    if [[ "$key_present" == true ]]; then
        printf 'stale\n' >"$credentials_repo/.git/git-crypt/keys/default"
    else
        rm -f "$credentials_repo/.git/git-crypt/keys/default"
    fi
    err="$(printf 'ключ\n' | HOME="$home_dir" DOTFILES_PLATFORM=test MAKE_STUB_UNLOCK_FAIL=1 \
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
printf 'ключ\n' | HOME="$home_dir" DOTFILES_PLATFORM=test bash "$credentials_repo/scripts/unlock-gitcrypt.sh" >/dev/null 2>&1 || unlock_rc=$?
unlock_passed=1
(( unlock_rc == 0 )) || unlock_passed=0
[[ -x "$credentials_repo/hooks/pre-commit.sh" ]] || unlock_passed=0
[[ ! -x "$credentials_repo/hooks/README.txt" ]] || unlock_passed=0
report "unlock_success_path_with_stubbed_make" "$unlock_passed"

rm -rf "$credentials_repo/hooks"
unlock_rc=0
printf 'ключ\n' | HOME="$home_dir" DOTFILES_PLATFORM=test bash "$credentials_repo/scripts/unlock-gitcrypt.sh" >/dev/null 2>&1 || unlock_rc=$?
unlock_passed=1
(( unlock_rc == 0 )) || unlock_passed=0
[[ ! -e "$credentials_repo/hooks" ]] || unlock_passed=0
report "unlock_succeeds_without_hooks_dir" "$unlock_passed"

full_out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" 2>/dev/null)" && full_rc=0 || full_rc=$?
full_passed=1
(( full_rc == 0 )) || full_passed=0
[[ "$full_out" != *"Секреты"* ]] || full_passed=0
report "install_full_run_unlocked_credentials_skips_secrets_hint" "$full_passed"

printf '\000GITCRYPT' >"$credentials_repo/git/gitconfig"
full_out="$(HOME="$home_dir" DOTFILES_PLATFORM=test bash "$monorepo/scripts/install.sh" 2>/dev/null)" && full_rc=0 || full_rc=$?
full_passed=1
(( full_rc == 0 )) || full_passed=0
[[ "$full_out" == *"Секреты заперты: scripts/unlock-gitcrypt.sh (ключ credentials)"* ]] || full_passed=0
report "install_full_run_locked_credentials_prints_secrets_hint" "$full_passed"


run_seed_case() {
    local case_name="$1" destination="$2" expected_rc="$3" expected_regular="$4"
    local out rc=0 passed=1
    out="$(HOME="$home_dir" seed_file zshrc "$destination" 2>"$fixture_root/seed.err")" || rc=$?
    (( rc == expected_rc )) || passed=0
    if [[ "$expected_regular" == true ]]; then
        [[ -f "$destination" && ! -L "$destination" ]] || passed=0
        [[ "$(cat "$destination")" == "zshrc" ]] || passed=0
    fi
    report "$case_name" "$passed"
}

mkdir -p "$home_dir/seed"
ln -s "$fixture_root/nowhere" "$home_dir/seed/dangling.ini"
run_seed_case "seed_dangling_symlink_replaced_by_copy" "$home_dir/seed/dangling.ini" 0 true

ln -s "$repo/zshrc" "$home_dir/seed/own.ini"
run_seed_case "seed_own_symlink_replaced_by_copy" "$home_dir/seed/own.ini" 0 true

ln -s "$fixture_root/foreign" "$home_dir/seed/foreign.ini"
run_seed_case "seed_foreign_symlink_refused" "$home_dir/seed/foreign.ini" 1 false
[[ -L "$home_dir/seed/foreign.ini" && "$(readlink "$home_dir/seed/foreign.ini")" == "$fixture_root/foreign" ]] \
    || report "seed_foreign_symlink_untouched" 0
foreign_err="$(cat "$fixture_root/seed.err")"
[[ "$foreign_err" == *"не наш симлинк"* ]] || report "seed_foreign_symlink_message" 0

printf 'original\n' >"$home_dir/seed/real.ini"
run_seed_case "seed_real_file_preserved" "$home_dir/seed/real.ini" 0 false
[[ "$(cat "$home_dir/seed/real.ini")" == "original" ]] || report "seed_real_file_content_kept" 0

seed_rc=0
HOME="$home_dir" seed_file absent-file "$home_dir/seed/absent.ini" >/dev/null 2>"$fixture_root/seed.err" || seed_rc=$?
seed_passed=1
(( seed_rc == 1 )) || seed_passed=0
[[ "$(cat "$fixture_root/seed.err")" == *"нет источника"* ]] || seed_passed=0
[[ ! -e "$home_dir/seed/absent.ini" ]] || seed_passed=0
report "seed_missing_source_refused" "$seed_passed"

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
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\nout=""\nwhile (($#)); do\n  case "$1" in\n    --output) out="$2"; shift 2 ;;\n    *) shift ;;\n  esac\ndone\nprintf "payload\\n" >"$out"\n' >"$stub_bin/curl"
chmod +x "$stub_bin/curl"
payload_checksum="$(printf 'payload\n' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
# shellcheck disable=SC2034
CACHE="$download_cache"
CACHE_FILES=()
download_rc=0
download "https://example.com/artifact" "$payload_checksum" "$download_cache/artifact" >/dev/null 2>&1 || download_rc=$?
download_passed=1
(( download_rc == 0 )) || download_passed=0
[[ -f "$download_cache/artifact" ]] || download_passed=0
[[ "${CACHE_FILES[*]}" == "$download_cache/artifact" ]] || download_passed=0
report "download_registers_destination_in_cache_files" "$download_passed"

# shellcheck source=/dev/null
source "$repository_root/platform/fedora/install/mihomo.sh"

mihomo_home="$fixture_root/mihomo-home"
mkdir -p "$mihomo_home/credentials/mihomo" "$mihomo_home/.config/mihomo"
# shellcheck disable=SC2034
PLATFORM_DIR="$repository_root/platform/fedora"
# shellcheck disable=SC2034
CONFIGURATION_HOME="$mihomo_home/.config"
# shellcheck disable=SC2034
CREDENTIALS="$mihomo_home/credentials"
mihomo_err="$fixture_root/mihomo-subscription.err"

: >"$mihomo_err"
apply_mihomo_subscription 2>"$mihomo_err"
missing_rc=$?
missing_passed=1
(( missing_rc == 0 )) || missing_passed=0
grep -q "нет $mihomo_home/credentials/mihomo/subscription-url - положи URL подписки в credentials" "$mihomo_err" || missing_passed=0
grep -qi vault "$mihomo_err" && missing_passed=0
report "mihomo_subscription_missing_credentials_continues_with_hint" "$missing_passed"

printf '\000GITCRYPT' >"$CREDENTIALS/mihomo/subscription-url"
: >"$mihomo_err"
apply_mihomo_subscription 2>"$mihomo_err"
locked_rc=$?
locked_passed=1
(( locked_rc == 0 )) || locked_passed=0
grep -q "подписка заперта - применится после scripts/unlock-gitcrypt.sh" "$mihomo_err" || locked_passed=0
grep -qi vault "$mihomo_err" && locked_passed=0
report "mihomo_subscription_locked_credentials_continues" "$locked_passed"

printf '   \n' >"$CREDENTIALS/mihomo/subscription-url"
: >"$mihomo_err"
apply_mihomo_subscription 2>"$mihomo_err"
empty_rc=$?
empty_passed=1
(( empty_rc == 1 )) || empty_passed=0
grep -q "$CONFIGURATION_HOME/mihomo/subscription-url пуст" "$mihomo_err" || empty_passed=0
report "mihomo_subscription_blank_file_fails" "$empty_passed"

printf 'http://example.com/sub\n' >"$CREDENTIALS/mihomo/subscription-url"
: >"$mihomo_err"
apply_mihomo_subscription 2>"$mihomo_err"
scheme_rc=$?
scheme_passed=1
(( scheme_rc == 1 )) || scheme_passed=0
grep -q "подписка должна начинаться с https://" "$mihomo_err" || scheme_passed=0
report "mihomo_subscription_non_https_fails" "$scheme_passed"

# shellcheck source=/dev/null
source "$repository_root/install/projects.sh"

printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/node"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/npm"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/uvx"
cat >"$stub_bin/docker" <<'EOF'
#!/usr/bin/env bash
if [[ "${DOCKER_STUB_OK:-0}" == "1" ]]; then
  exit 0
fi
exit 1
EOF
cat >"$stub_bin/curl" <<'EOF'
#!/usr/bin/env bash
[[ -n "${CURL_STUB_LOG:-}" ]] && printf '%s\n' "$*" >>"$CURL_STUB_LOG"
if [[ "$1" == "-fsSL" ]]; then
  mkdir -p "$HOME/.pi/agent/install" "$HOME/.pi/agent/bin"
  : >"$HOME/.pi/agent/install/managed-install.json"
  printf '#!/bin/sh\nexit 0\n' >"$HOME/.pi/agent/bin/pi"
  chmod +x "$HOME/.pi/agent/bin/pi"
fi
exit 0
EOF
chmod +x "$stub_bin/node" "$stub_bin/npm" "$stub_bin/uvx" "$stub_bin/docker" "$stub_bin/curl"
export GIT_STUB_ORIGIN="https://github.com/s3nn1k/pi-agent.git"

prepare_projects_home() {
    local projects_home="$1"
    mkdir -p "$projects_home/.pi/agent/.git"
}

mark_projects_managed() {
    local projects_home="$1"
    mkdir -p "$projects_home/.pi/agent/install" "$projects_home/.pi/agent/bin"
    : >"$projects_home/.pi/agent/install/managed-install.json"
    printf '#!/bin/sh\nexit 0\n' >"$projects_home/.pi/agent/bin/pi"
    chmod +x "$projects_home/.pi/agent/bin/pi"
}

projects_home="$fixture_root/projects-home-install"
prepare_projects_home "$projects_home"
projects_out="$(HOME="$projects_home" run_projects 2>"$fixture_root/projects.err")" && projects_rc=0 || projects_rc=$?
projects_passed=1
(( projects_rc == 0 )) || projects_passed=0
[[ "$projects_out" == *"pi: managed install"* ]] || projects_passed=0
[[ "$projects_out" != *"уже стоит"* ]] || projects_passed=0
[[ -f "$projects_home/.pi/agent/install/managed-install.json" ]] || projects_passed=0
[[ -x "$projects_home/.pi/agent/bin/pi" ]] || projects_passed=0
[[ -d "$projects_home/projects/work" ]] || projects_passed=0
[[ ! -e "$projects_home/pi-sandbox-installed.marker" ]] || projects_passed=0
[[ "$projects_out" == *"pi-sandbox: docker недоступен"* ]] || projects_passed=0
[[ ! -s "$fixture_root/projects.err" ]] || projects_passed=0
report "projects_managed_install_when_absent_skips_sandbox_without_docker" "$projects_passed"

projects_home="$fixture_root/projects-home-present"
prepare_projects_home "$projects_home"
mark_projects_managed "$projects_home"
: >"$fixture_root/curl.log"
export CURL_STUB_LOG="$fixture_root/curl.log"
projects_out="$(HOME="$projects_home" run_projects 2>/dev/null)" && projects_rc=0 || projects_rc=$?
unset CURL_STUB_LOG
projects_passed=1
(( projects_rc == 0 )) || projects_passed=0
[[ "$projects_out" == *"pi: managed install уже стоит"* ]] || projects_passed=0
[[ ! -s "$fixture_root/curl.log" ]] || projects_passed=0
report "projects_managed_install_skipped_when_present" "$projects_passed"

projects_home="$fixture_root/projects-home-sandbox"
prepare_projects_home "$projects_home"
mark_projects_managed "$projects_home"
projects_out="$(DOCKER_STUB_OK=1 HOME="$projects_home" run_projects 2>/dev/null)" && projects_rc=0 || projects_rc=$?
projects_passed=1
(( projects_rc == 0 )) || projects_passed=0
[[ -f "$projects_home/pi-sandbox-installed.marker" ]] || projects_passed=0
report "projects_installs_pi_sandbox_when_docker_available" "$projects_passed"
unset GIT_STUB_ORIGIN

printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/sway"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/foot"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/rofi"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/systemctl"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/chsh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub_bin/sha256sum"
printf '#!/usr/bin/env bash\nprintf "/bin/zsh\\n"\n' >"$stub_bin/getent"
cat >"$stub_bin/swaymsg" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-r" ]]; then
  printf '%s\n' '[{"active": true, "name": "eDP-1"}]'
fi
exit 0
EOF
cat >"$stub_bin/curl" <<'EOF'
#!/usr/bin/env bash
out=""
while (($#)); do
  case "$1" in
    --output) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[[ -n "$out" ]] && printf 'payload\n' >"$out"
exit 0
EOF
chmod +x "$stub_bin/sway" "$stub_bin/foot" "$stub_bin/rofi" "$stub_bin/systemctl" \
    "$stub_bin/chsh" "$stub_bin/sha256sum" "$stub_bin/getent" "$stub_bin/swaymsg" "$stub_bin/curl"
# shellcheck source=/dev/null
source "$repository_root/install/configs.sh"

configs_home="$fixture_root/configs-home"
mkdir -p "$configs_home/.config" "$configs_home/bin" "$configs_home/.cache"
configs_rc=0
(
    set -e
    REPOSITORY="$repository_root" PLATFORM_DIR="$repository_root/platform/fedora" \
        CONFIGURATION_HOME="$configs_home/.config" LOCAL_BIN="$configs_home/bin" \
        CACHE="$configs_home/.cache" HOME="$configs_home" run_configs
) >/dev/null 2>"$fixture_root/configs.err" || configs_rc=$?
configs_passed=1
(( configs_rc == 0 )) || configs_passed=0
[[ -d "$configs_home/.config/sway" ]] || configs_passed=0
[[ "$(head -n 1 "$configs_home/.config/sway/output.conf")" == "# generated by dotfiles" ]] || configs_passed=0
[[ "$(sed -n '2p' "$configs_home/.config/sway/output.conf")" == "output eDP-1 scale 2.25" ]] || configs_passed=0
[[ -L "$configs_home/.config/sway/config" ]] || configs_passed=0
[[ -z "$(cat "$fixture_root/configs.err")" ]] || configs_passed=0
report "platform_configs_creates_sway_dir_and_writes_output_conf" "$configs_passed"

check_steps_repo="$fixture_root/check-steps-repo"
mkdir -p "$check_steps_repo/scripts" "$check_steps_repo/install" \
    "$check_steps_repo/platform/fedora/install" "$check_steps_repo/platform/macos/install"
cp "$repository_root/install/lib.sh" "$check_steps_repo/install/lib.sh"
cp "$repository_root/scripts/check-steps.sh" "$check_steps_repo/scripts/check-steps.sh"
printf '# shellcheck shell=bash\nSTEP_ORDER=(alpha)\nFINISH_NOTES=()\nrequire_platform() { :; }\n' \
    >"$check_steps_repo/platform/fedora/lib.sh"
printf '# shellcheck shell=bash\nSTEP_ORDER=(alpha)\nFINISH_NOTES=()\nrequire_platform() { :; }\n' \
    >"$check_steps_repo/platform/macos/lib.sh"
printf '# shellcheck shell=bash\nrun_alpha() { :; }\n' >"$check_steps_repo/install/steps.sh"

run_check_steps_case() {
    local case_name="$1" expected_rc="$2" expected_stderr="$3"
    local rc=0 err passed=1
    err="$(HOME="$home_dir" bash "$check_steps_repo/scripts/check-steps.sh" 2>&1 >/dev/null)" || rc=$?
    (( rc == expected_rc )) || passed=0
    [[ "$err" == "$expected_stderr" ]] || passed=0
    report "$case_name" "$passed"
}

run_check_steps_case "check_steps_consistent_steps_pass_silently" 0 ""

printf '# shellcheck shell=bash\nSTEP_ORDER=(alpha beta)\nFINISH_NOTES=()\nrequire_platform() { :; }\n' \
    >"$check_steps_repo/platform/fedora/lib.sh"
run_check_steps_case "check_steps_missing_run_function_fails_for_its_platform" 1 "fedora: нет run_beta"

printf '# shellcheck shell=bash\nSTEP_ORDER=(alpha)\nFINISH_NOTES=()\nrequire_platform() { :; }\n' \
    >"$check_steps_repo/platform/fedora/lib.sh"
printf '# shellcheck shell=bash\nrun_alpha() { :; }\nrun_orphan() { :; }\n' >"$check_steps_repo/install/steps.sh"
run_check_steps_case "check_steps_orphan_run_function_fails_for_both_platforms" 1 \
    $'fedora: шаг orphan не входит в STEP_ORDER\nmacos: шаг orphan не входит в STEP_ORDER'

printf '# shellcheck shell=bash\nrun_alpha() { :; }\n' >"$check_steps_repo/install/steps.sh"
printf '# shellcheck shell=bash\nSTEP_ORDER=(alpha delta)\nFINISH_NOTES=()\nrequire_platform() { :; }\n' \
    >"$check_steps_repo/platform/macos/lib.sh"
run_check_steps_case "check_steps_missing_run_function_on_macos_fails" 1 "macos: нет run_delta"

echo "итог: $((case_index - failures))/$case_index кейсов ok, $failures FAIL"
(( failures == 0 )) || exit 1
