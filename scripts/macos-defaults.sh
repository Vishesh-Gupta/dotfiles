#!/usr/bin/env bash
#
# macOS system settings for a development machine. Run by the installer when
# "macOS settings" is ticked in the menu, or directly:
#   ./scripts/macos-defaults.sh [--dry-run]
#
# Safe to re-run: it only writes values that differ, prints the previous value
# of each one it changes, and restarts Finder/Dock only when something changed.
# To undo a setting, change it in System Settings or run
# `defaults delete <domain> <key>`.
#
# Must stay compatible with macOS's /bin/bash 3.2.

set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "macos-defaults.sh only applies to macOS."
  exit 1
fi

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
fi

RESTART=""

# set_default <app to restart, or -> <domain> <key> <bool|int|string> <value>
set_default() {
  local app="$1" domain="$2" key="$3" type="$4" value="$5"
  local current want="$5"
  if [[ "$type" == "bool" ]]; then
    # `defaults read` prints booleans as 1 and 0.
    if [[ "$value" == "true" ]]; then want=1; else want=0; fi
  fi
  current="$(defaults read "$domain" "$key" 2>/dev/null || true)"
  if [[ "$current" == "$want" ]]; then
    return 0
  fi

  echo "[macos] $domain $key = $value (was: ${current:-not set})"
  if (( DRY_RUN )); then
    return 0
  fi
  defaults write "$domain" "$key" "-$type" "$value"
  if [[ "$app" != "-" ]] && [[ " $RESTART " != *" $app "* ]]; then
    RESTART="$RESTART $app"
  fi
}

# Keyboard: fast key repeat (applies after you log out and back in), and
# holding a key repeats it instead of opening the accent picker.
set_default - NSGlobalDomain KeyRepeat int 2
set_default - NSGlobalDomain InitialKeyRepeat int 15
set_default - NSGlobalDomain ApplePressAndHoldEnabled bool false

# Typing: no automatic rewriting of what you type (it breaks code and commands).
set_default - NSGlobalDomain NSAutomaticSpellingCorrectionEnabled bool false
set_default - NSGlobalDomain NSAutomaticCapitalizationEnabled bool false
set_default - NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled bool false
set_default - NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled bool false
set_default - NSGlobalDomain NSAutomaticDashSubstitutionEnabled bool false

# Finder: show hidden files, file extensions, the path bar and the status bar;
# folders first; search the current folder; no warning when changing an extension.
set_default Finder NSGlobalDomain AppleShowAllExtensions bool true
set_default Finder com.apple.finder AppleShowAllFiles bool true
set_default Finder com.apple.finder ShowPathbar bool true
set_default Finder com.apple.finder ShowStatusBar bool true
set_default Finder com.apple.finder _FXSortFoldersFirst bool true
set_default Finder com.apple.finder FXDefaultSearchScope string SCcf
set_default Finder com.apple.finder FXEnableExtensionChangeWarning bool false

# No .DS_Store files on network shares and USB drives.
set_default - com.apple.desktopservices DSDontWriteNetworkStores bool true
set_default - com.apple.desktopservices DSDontWriteUSBStores bool true

# Dock: hide automatically, no recent apps, and keep Spaces in a fixed order.
set_default Dock com.apple.dock autohide bool true
set_default Dock com.apple.dock show-recents bool false
set_default Dock com.apple.dock mru-spaces bool false

# Screenshots go to ~/Screenshots, not the Desktop.
if (( ! DRY_RUN )); then
  mkdir -p "$HOME/Screenshots"
fi
set_default SystemUIServer com.apple.screencapture location string "$HOME/Screenshots"

for app in $RESTART; do
  echo "[macos] restart $app"
  killall "$app" >/dev/null 2>&1 || true
done

if (( DRY_RUN )); then
  echo "[macos] dry run: nothing was changed"
elif [[ -n "$RESTART" ]]; then
  echo "[macos] done. Log out and back in for the key repeat settings."
else
  echo "[macos] settings already applied"
fi
