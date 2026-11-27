#!/usr/bin/env bash
set -euo pipefail
# shellcheck shell=bash disable=SC2153
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/../install/lib.sh"

load_platform

CREDENTIALS="$HOME/credentials"
CANARY_PATH="git/gitconfig"

fail() {
    echo "unlock-gitcrypt: $*" >&2
    exit 1
}

verify_decrypted() {
    [[ -f "$CREDENTIALS/$CANARY_PATH" ]] ||
        fail "decryption canary file is missing after unlock: $CREDENTIALS/$CANARY_PATH"
    if is_git_crypt_locked "$CREDENTIALS/$CANARY_PATH"; then
        fail "$CREDENTIALS is still encrypted after unlock: $CREDENTIALS/$CANARY_PATH
probable cause: rotated git-crypt key - the installed key is stale, so 'make unlock' was a no-op
treatment: cd $CREDENTIALS && make lock && make unlock (paste the new base64 key, or run VAULT_KEY=<key> make unlock)"
    fi
}

main() {
    [[ -d "$CREDENTIALS" ]] || fail "repository is missing: $CREDENTIALS"
    chmod 700 "$CREDENTIALS"/scripts/*.sh 2>/dev/null || true
    [[ -x "$CREDENTIALS/scripts/git-crypt-repo.sh" ]] ||
        fail "нет $CREDENTIALS/scripts/git-crypt-repo.sh; обнови ~/credentials (git pull)"

    local key had_key=false
    [[ -f "$CREDENTIALS/.git/git-crypt/keys/default" ]] && had_key=true
    read -r -s -p "ключ credentials: " key
    echo
    export VAULT_KEY="$key"
    local hooks_path
    hooks_path="$(git -C "$CREDENTIALS" config --get core.hooksPath 2>/dev/null || true)"
    if [[ "$hooks_path" == /* && "$hooks_path" != "$CREDENTIALS"* ]]; then
        git -C "$CREDENTIALS" config --unset core.hooksPath
    fi
    (
        cd "$CREDENTIALS"
        make init
        make unlock
    ) || {
        if [[ "$had_key" == true ]]; then
            fail 'unlock failed: ключ уже был установлен, make init/unlock упал по другой причине — проверь вручную'
        fi
        rm -f "$CREDENTIALS/.git/git-crypt/keys/default"
        fail 'unlock failed: key not installed, repo still locked - re-run with the correct key'
    }
    unset key VAULT_KEY 2>/dev/null || true
    verify_decrypted

    make -C "$CREDENTIALS" install

    platform_after_unlock

    find "$CREDENTIALS" -type d -exec chmod 700 {} +
    find "$CREDENTIALS" -type f -not -path '*/scripts/*' -exec chmod 600 {} +
    chmod 700 "$CREDENTIALS"/scripts/*.sh
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main
fi
