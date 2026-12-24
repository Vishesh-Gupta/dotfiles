# Tool integrations and lazy completion.

if command -v zoxide >/dev/null 2>&1; then
  # Override cd with zoxide's smarter jump behavior.
  _cached_init zoxide zoxide init zsh --cmd cd
fi

if command -v mise >/dev/null 2>&1; then
  # Puts the tool versions from mise.toml / .tool-versions on PATH per directory.
  # Not cached: the output embeds this shell's PATH.
  eval "$(mise activate zsh)"
fi

if (( _use_fancy_shell )) && command -v atuin >/dev/null 2>&1; then
  # Takes over Ctrl-R from fzf (loaded earlier); the up arrow keeps its usual behavior.
  _cached_init atuin atuin init zsh --disable-up-arrow
fi

if command -v direnv >/dev/null 2>&1; then
  _cached_init direnv direnv hook zsh
fi

# Tab completion for the `dotfiles` command.
_dotfiles() {
  local -a cmds=(
    'install:pick tools from the menu and install them'
    'update:pull the latest dotfiles and re-apply your selection'
    'upgrade:upgrade tools, AI agents and shell plugins'
    'onboard:set git name and email, sign in to GitHub'
    'doctor:check tools, linked files, login shell and sign-ins'
    'list:show the tool catalog'
    'dir:print the dotfiles checkout path'
  )
  if (( CURRENT == 2 )); then
    _describe 'command' cmds
  elif [[ "${words[2]}" == (install|update) ]]; then
    _arguments '--all[install everything]' '--yes[reuse the saved selection]' \
      '--tools[install exactly these ids]:ids:' '--dry-run[print actions only]' \
      '--copy[copy files]' '--link[symlink files]' '--no-packages[only sync dotfiles]'
  fi
}
(( $+functions[compdef] )) && compdef _dotfiles dotfiles

if command -v entire >/dev/null 2>&1; then
  _entire_lazy_completion() {
    unfunction _entire_lazy_completion 2>/dev/null
    eval "$(entire completion zsh)"
  }
  compdef _entire_lazy_completion entire
fi
