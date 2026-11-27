source "$HOME/.zprofile"

[ -f "$HOME/credentials/ssh/wrapper.zsh" ] && source "$HOME/credentials/ssh/wrapper.zsh"

eval "$(oh-my-posh init zsh --config "${XDG_CONFIG_HOME:-$HOME/.config}/omp/prompt.omp.json")"

zsh_share=/usr/share
[[ -d "$zsh_share/zsh-syntax-highlighting" ]] || zsh_share="$(brew --prefix)/share"

[[ -d "$zsh_share/zsh-completions" ]] && fpath=("$zsh_share/zsh-completions" $fpath)

autoload -Uz compinit
compinit

source "$zsh_share/zsh-autosuggestions/zsh-autosuggestions.zsh"
source "$zsh_share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'

export PATH="$HOME/.pi/agent/bin:$PATH"
pi() { "$HOME/pi-sandbox/bin/pi-run" "$@"; }

if [[ "$(uname -s)" == Linux ]]; then
    export QT_QPA_PLATFORMTHEME=gtk3
fi

if [[ "$(uname -s)" == Darwin ]]; then
    ssh-keychain-add() {
        local k n=0
        for k in ~/.ssh/*(N); do
            [[ -f $k ]] || continue
            head -1 "$k" 2>/dev/null | grep -q "PRIVATE KEY" || continue
            ssh-add --apple-use-keychain "$k" && n=$((n+1))
        done
        echo "ssh-keychain-add: $n key(s) now in agent"
        ssh-add -l 2>/dev/null
    }
    if [[ -n "$SSH_AUTH_SOCK" ]] && ! ssh-add -l &>/dev/null; then
        ssh-add -A 2>/dev/null
    fi
fi
