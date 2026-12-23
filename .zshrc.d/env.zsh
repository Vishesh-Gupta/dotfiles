# Core environment and PATH handling.

_use_fancy_shell=0
if [[ -o interactive ]] && [[ "${TERM:-}" != "dumb" ]]; then
  _use_fancy_shell=1
fi

if (( $+commands[nvim] )); then
  export EDITOR=nvim
elif (( $+commands[vim] )); then
  export EDITOR=vim
else
  export EDITOR=vi
fi
export VISUAL="$EDITOR"

: "${GOPATH:=$HOME/go}"
export GOPATH

path=(
  /opt/homebrew/bin
  /opt/homebrew/sbin
  $HOME/.local/bin
  $HOME/.cargo/bin
  $HOME/Library/Python/*/bin(N-/On)
  $HOME/.antigravity/antigravity/bin
  $path
  $GOPATH/bin
)

# Drop directories that don't exist on this machine and de-duplicate,
# keeping the first occurrence.
path=($^path(N-/))
typeset -U path PATH

# Source a tool's shell integration (`starship init zsh`, `fzf --zsh`, ...) from
# a cache file, so new shells don't run the tool each time. The cache is rebuilt
# when the tool's binary or its mise install changes; `dotfiles install` and
# `dotfiles upgrade` clear it. Only for output that is the same in every shell:
# `mise activate` embeds the current PATH and must not be cached.
_cached_init() {
  local name="$1"
  shift
  local cache="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/init/$name.zsh"
  if [[ ! -s "$cache" || "$commands[$1]" -nt "$cache" \
        || "$HOME/.local/share/mise/installs/$name" -nt "$cache" ]]; then
    mkdir -p "${cache:h}" 2>/dev/null
    if { "$@" >| "$cache.$$" } 2>/dev/null && [[ -s "$cache.$$" ]]; then
      mv -f "$cache.$$" "$cache"
    else
      # Unwritable cache dir or a failing tool: run it directly this once.
      rm -f "$cache.$$" 2>/dev/null
      eval "$("$@")"
      return
    fi
  fi
  source "$cache"
}
