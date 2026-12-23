# Oh My Zsh bootstrap.

export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME=""

# Directory jumping is handled by zoxide (see tools.zsh), so no `z` plugin.
plugins=(git colored-man-pages)
if (( _use_fancy_shell )); then
  plugins+=(rust)
fi

# Docker CLI completion path (compinit handled by OMZ).
fpath=("$HOME/.docker/completions" $fpath)

# No update check at shell start; `dotfiles upgrade` updates Oh My Zsh and plugins.
zstyle ':omz:update' mode disabled

if [[ -r "$ZSH/oh-my-zsh.sh" ]]; then
  source "$ZSH/oh-my-zsh.sh"
else
  # -i: skip insecure (group/world-writable) completion dirs instead of prompting.
  autoload -Uz compinit && compinit -i
fi

# The rest is loaded here, not through Oh My Zsh's plugin list, so fzf's key
# bindings can come from the init cache. The order matters: fzf, then fzf-tab,
# then the plugins that wrap widgets (autosuggestions, syntax highlighting),
# then history-substring-search.
if (( _use_fancy_shell )); then
  # --zsh needs fzf >= 0.48; an older fzf prints nothing and is skipped.
  (( $+commands[fzf] )) && _cached_init fzf fzf --zsh

  for _plugin in \
    "$ZSH/custom/plugins/fzf-tab/fzf-tab.plugin.zsh" \
    "$ZSH/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" \
    "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh" \
    "$ZSH/plugins/history-substring-search/history-substring-search.plugin.zsh"; do
    [[ -r "$_plugin" ]] && source "$_plugin"
  done
  unset _plugin
fi
