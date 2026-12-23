# Prompt setup. Config lives in ~/.config/starship.toml.

if (( _use_fancy_shell )) && (( $+commands[starship] )); then
  _cached_init starship starship init zsh --print-full-init
fi
