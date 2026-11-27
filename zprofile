export EDITOR=nvim
export VISUAL=nvim

if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
fi

export PATH="$HOME/.local/bin:$PATH"
export GOBIN="$HOME/.local/bin"

command -v go >/dev/null 2>&1 && export PATH="$PATH:$(go env GOPATH)/bin"

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [[ -z "${SSH_AUTH_SOCK:-}" && -d "$runtime_dir" ]]; then
    export SSH_AUTH_SOCK="$runtime_dir/ssh-agent.sock"
fi
