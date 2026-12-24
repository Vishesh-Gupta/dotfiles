#!/usr/bin/env bash
#
# One installer for macOS and Debian/Ubuntu. Shows a menu of tools from
# tools.conf, then installs the selection: system packages from apt (Debian)
# or Homebrew (macOS apps), CLI tools, runtimes and AI agents from mise, so
# both platforms get the same versions.
#
# Must stay compatible with macOS's /bin/bash 3.2: no associative arrays,
# mapfile, ${var,,} or expansions of possibly-empty arrays under `set -u`.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="$REPO_ROOT/tools.conf"
STATE_DIR="$HOME/.config/dotfiles"
SELECTION_FILE="$STATE_DIR/selected-tools"
MISE_CONFIG="$HOME/.config/mise/config.toml"
MISE_BIN="$HOME/.local/bin/mise"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

INSTALL_MODE="link"
SELF_DESTRUCT=0
DRY_RUN=0
INSTALL_PACKAGES=1
INTERACTIVE=1
# Steps that failed but did not stop the rest of the install.
FAILED=()
# Every path in $HOME this run links or copies; `dotfiles doctor` checks them.
MANAGED=()
SELECT_ALL=0
SELECT_RECOMMENDED=0
TOOLS_ARG=""
LIST_ONLY=0

# What the dotfiles themselves need: zsh for the config, git and curl to fetch.
APT_PACKAGES=(
  ca-certificates
  curl
  git
  unzip
  zsh
)
# Added only when a Node.js tool is selected: native npm modules (e.g.
# gemini-cli's node-pty) are compiled with node-gyp.
APT_BUILD_PACKAGES=(
  build-essential
  python3
)

usage() {
  cat <<'EOF'
Usage: ./scripts/install.sh [options]

Without options, shows a menu to pick tools. Nothing is ticked the first time;
later runs start from your last choice.

Tool selection:
  --yes             Skip the menu; reuse the last selection (nothing, if there is none)
  --recommended     Skip the menu; install the recommended set (marked "rec" in --list)
  --all             Skip the menu; install everything in tools.conf
  --tools a,b,c     Skip the menu; install exactly these tool ids
  --list            Show the tool catalog and exit

Install options:
  --link            Symlink files from repo into $HOME (default)
  --copy            Copy files into $HOME (needed for self-destruct mode)
  --self-destruct   Delete the repo after successful install
  --no-packages     Only sync dotfiles; skip the menu and all package installs
  --dry-run         Print actions without making changes
  -h, --help        Show help
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --link) INSTALL_MODE="link" ;;
    --copy) INSTALL_MODE="copy" ;;
    --self-destruct) SELF_DESTRUCT=1 ;;
    --no-packages) INSTALL_PACKAGES=0 ;;
    --dry-run) DRY_RUN=1 ;;
    --yes|-y) INTERACTIVE=0 ;;
    --all) INTERACTIVE=0; SELECT_ALL=1 ;;
    --recommended) INTERACTIVE=0; SELECT_RECOMMENDED=1 ;;
    --tools)
      [[ $# -ge 2 ]] || { echo "--tools needs a comma-separated list of ids"; exit 1; }
      INTERACTIVE=0
      TOOLS_ARG="$2"
      shift
      ;;
    --tools=*) INTERACTIVE=0; TOOLS_ARG="${1#--tools=}" ;;
    --list) LIST_ONLY=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      usage
      exit 1
      ;;
  esac
  shift
done

if (( SELF_DESTRUCT )) && [[ "$INSTALL_MODE" != "copy" ]]; then
  echo "--self-destruct requires --copy (symlinks would break after repo deletion)."
  exit 1
fi

detect_platform() {
  case "$(uname -s)" in
    Darwin)
      echo "macos"
      ;;
    Linux)
      local id="" id_like=""
      if [[ -r /etc/os-release ]]; then
        # Absent on macOS, where shellcheck -x would fail to follow it.
        # shellcheck source=/dev/null
        id="$(. /etc/os-release && echo "${ID:-}")"
        # shellcheck source=/dev/null
        id_like="$(. /etc/os-release && echo "${ID_LIKE:-}")"
      fi
      if [[ " $id $id_like " == *" debian "* ]]; then
        echo "debian"
      else
        echo "unsupported"
      fi
      ;;
    *)
      echo "unsupported"
      ;;
  esac
}

PLATFORM="$(detect_platform)"
if [[ "$PLATFORM" == "unsupported" ]] && [[ "${DOTFILES_SKIP_OS_CHECK:-0}" != "1" ]]; then
  echo "Supported platforms: macOS and Debian-based Linux (Debian, Ubuntu, ...)."
  exit 1
fi

run_cmd() {
  if (( DRY_RUN )); then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}

# Run a command as root: directly when already root (containers), else via sudo.
as_root() {
  if (( EUID == 0 )); then
    run_cmd "$@"
  elif command -v sudo >/dev/null 2>&1; then
    run_cmd sudo "$@"
  else
    echo "Need root for: $* (run as root or install sudo)."
    return 1
  fi
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# ---------------------------------------------------------------------------
# Tool catalog and selection (parallel arrays; bash 3.2 has no assoc arrays)
# ---------------------------------------------------------------------------

T_ID=()
T_SECTION=()
T_LABEL=()
T_DEFAULT=()
T_KIND=()
T_SPEC=()
T_ON=()

load_catalog() {
  local line id section label default kind spec
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "${line//[[:space:]]/}" || "$line" == \#* ]] && continue
    IFS='|' read -r id section label default kind spec <<<"$line"
    kind="$(trim "$kind")"
    if [[ "$kind" == "brew-cask" || "$kind" == "macos-script" ]] && [[ "$PLATFORM" != "macos" ]]; then
      continue
    fi
    # macOS already uses zsh as the login shell.
    if [[ "$kind" == "builtin" && "$(trim "$spec")" == "login-shell" ]] && [[ "$PLATFORM" == "macos" ]]; then
      continue
    fi
    T_ID+=("$(trim "$id")")
    T_SECTION+=("$(trim "$section")")
    T_LABEL+=("$(trim "$label")")
    T_DEFAULT+=("$(trim "$default")")
    T_KIND+=("$kind")
    T_SPEC+=("$(trim "$spec")")
    T_ON+=(0)
  done < "$CATALOG"
}

tool_index() {
  local i
  for i in "${!T_ID[@]}"; do
    if [[ "${T_ID[$i]}" == "$1" ]]; then
      echo "$i"
      return 0
    fi
  done
  return 1
}

# Tick exactly the given ids (comma or whitespace separated).
# Unknown ids are an error unless the second argument is 0.
select_ids() {
  local i id idx
  for i in "${!T_ID[@]}"; do T_ON[i]=0; done
  for id in ${1//,/ }; do
    if idx="$(tool_index "$id")"; then
      T_ON[idx]=1
    elif (( ${2:-1} )); then
      echo "Unknown tool id: '$id' (see: ./scripts/install.sh --list)"
      exit 1
    fi
  done
}

select_recommended() {
  local i
  for i in "${!T_ID[@]}"; do
    [[ "${T_DEFAULT[$i]}" == "rec" ]] && T_ON[i]=1
  done
  return 0
}

# Ids that used to be installed without asking. Selections saved before they
# became menu entries keep them, so an update does not drop those tools.
FORMER_CORE="fzf fd ripgrep bat eza zoxide starship delta omz loginzsh"

init_selection() {
  local i saved
  if [[ -n "$TOOLS_ARG" ]]; then
    select_ids "$TOOLS_ARG"
  elif (( SELECT_ALL )); then
    for i in "${!T_ID[@]}"; do T_ON[i]=1; done
  elif (( SELECT_RECOMMENDED )); then
    select_recommended
  elif [[ -r "$SELECTION_FILE" ]]; then
    saved="$(tr '\n' ' ' < "$SELECTION_FILE")"
    [[ -e "$STATE_DIR/selection-v2" ]] || saved+=" $FORMER_CORE"
    # Ids that no longer exist in the catalog (or on this platform) are ignored.
    select_ids "$saved" 0
  fi
  # Otherwise nothing is ticked: every tool is a choice.
}

list_catalog() {
  local i prev=""
  for i in "${!T_ID[@]}"; do
    if [[ "${T_SECTION[$i]}" != "$prev" ]]; then
      prev="${T_SECTION[$i]}"
      printf '\n%s\n' "$prev"
    fi
    printf '  %-10s %-4s %s\n' "${T_ID[$i]}" "${T_DEFAULT[$i]}" "${T_LABEL[$i]}"
  done
}

have_tty() {
  { : <>/dev/tty; } 2>/dev/null
}

restore_tty() {
  stty "$1" <&3 2>/dev/null || true
  printf '\033[?25h\033[?1049l' >&3
}

# Checkbox menu on /dev/tty (works under `curl ... | bash`, where stdin is the script).
choose_tools() {
  local rows=() i prev="" cursor=-1
  for i in "${!T_ID[@]}"; do
    if [[ "${T_SECTION[$i]}" != "$prev" ]]; then
      prev="${T_SECTION[$i]}"
      rows+=("h:$prev")
    fi
    rows+=("i:$i")
    (( cursor < 0 )) && cursor=$(( ${#rows[@]} - 1 ))
  done
  (( cursor >= 0 )) || return 0

  exec 3<>/dev/tty
  local saved_stty
  saved_stty="$(stty -g <&3)"
  printf '\033[?1049h\033[?25l' >&3
  # shellcheck disable=SC2064  # expand saved_stty now
  trap "restore_tty '$saved_stty'" EXIT
  trap 'exit 130' INT TERM

  local height top=0 key rest row idx mark n r
  n=${#rows[@]}
  while true; do
    height="$(stty size <&3 2>/dev/null | cut -d' ' -f1)"
    height=$(( ${height:-24} - 6 ))
    (( height < 5 )) && height=5
    (( cursor < top )) && top=$cursor
    (( cursor >= top + height )) && top=$(( cursor - height + 1 ))
    # Keep the first section header visible when near the top.
    (( top == 1 )) && top=0

    {
      printf '\033[H\033[2J'
      printf '\033[1mDotfiles setup: choose what to install\033[0m\n'
      printf '\033[2m↑/↓ move · space toggle · r recommended · a all · n none · enter install · q quit\033[0m\n'
      printf '\033[2mOnly what you tick is installed. The zsh config files are always linked.\033[0m\n\n'
      for (( r = top; r < n && r < top + height; r++ )); do
        row="${rows[$r]}"
        if [[ "$row" == h:* ]]; then
          printf '\033[1;34m%s\033[0m\n' "${row#h:}"
          continue
        fi
        idx="${row#i:}"
        if (( T_ON[idx] )); then mark='[x]'; else mark='[ ]'; fi
        if (( r == cursor )); then
          printf '\033[1;36m> %s %s\033[0m\n' "$mark" "${T_LABEL[$idx]}"
        else
          printf '  %s %s\n' "$mark" "${T_LABEL[$idx]}"
        fi
      done
      (( top + height < n )) && printf '\033[2m  ↓ more\033[0m\n'
    } >&3

    IFS= read -rsn1 key <&3 || key="q"
    if [[ "$key" == $'\033' ]]; then
      IFS= read -rsn2 rest <&3 || rest=""
      key+="$rest"
    fi
    case "$key" in
      $'\033[A'|k)
        r=$(( cursor - 1 ))
        while (( r >= 0 )) && [[ "${rows[$r]}" == h:* ]]; do r=$(( r - 1 )); done
        (( r >= 0 )) && cursor=$r
        ;;
      $'\033[B'|j)
        r=$(( cursor + 1 ))
        while (( r < n )) && [[ "${rows[$r]}" == h:* ]]; do r=$(( r + 1 )); done
        (( r < n )) && cursor=$r
        ;;
      " "|x)
        idx="${rows[$cursor]#i:}"
        T_ON[idx]=$(( 1 - T_ON[idx] ))
        ;;
      a)
        for i in "${!T_ID[@]}"; do T_ON[i]=1; done
        ;;
      r)
        select_recommended
        ;;
      n)
        for i in "${!T_ID[@]}"; do T_ON[i]=0; done
        ;;
      ""|$'\n'|$'\r')
        break
        ;;
      q|Q)
        restore_tty "$saved_stty"
        trap - EXIT INT TERM
        echo "Cancelled. Nothing was installed."
        exit 1
        ;;
    esac
  done

  restore_tty "$saved_stty"
  exec 3>&-
  trap - EXIT INT TERM
}

is_selected() {
  local idx
  idx="$(tool_index "$1")" && (( T_ON[idx] ))
}

is_selected_kind() {
  local i
  for i in "${!T_ID[@]}"; do
    if (( T_ON[i] )) && [[ "${T_KIND[$i]}" == "$1" ]]; then
      return 0
    fi
  done
  return 1
}

print_selection() {
  local i out=""
  for i in "${!T_ID[@]}"; do
    if (( T_ON[i] )); then
      out+="${out:+, }${T_ID[$i]}"
    fi
  done
  echo "[tools] ${out:-nothing selected}"
}

save_selection() {
  local i
  echo "[state] $SELECTION_FILE"
  (( DRY_RUN )) && return 0
  mkdir -p "$STATE_DIR"
  : > "$SELECTION_FILE"
  for i in "${!T_ID[@]}"; do
    if (( T_ON[i] )); then
      echo "${T_ID[$i]}" >> "$SELECTION_FILE"
    fi
  done
  : > "$STATE_DIR/selection-v2"
}

# ---------------------------------------------------------------------------
# Installers
# ---------------------------------------------------------------------------

ensure_homebrew() {
  if command -v brew >/dev/null 2>&1; then
    return 0
  fi
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    return 0
  fi

  if (( DRY_RUN )); then
    echo "[dry-run] Homebrew is missing; would install Homebrew."
    return 0
  fi

  echo "Homebrew not found. Installing Homebrew..."
  local brew_install
  brew_install="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  if (( INTERACTIVE )) && have_tty; then
    /bin/bash -c "$brew_install" </dev/tty
  else
    # --yes/--all or no terminal: let Homebrew run without prompting.
    NONINTERACTIVE=1 /bin/bash -c "$brew_install" </dev/null
  fi
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    echo "Homebrew installed but brew binary not found on PATH."
    exit 1
  fi
}

install_system_packages() {
  case "$PLATFORM" in
    macos)
      # zsh and curl ship with macOS; git comes with the Command Line Tools.
      if ! xcode-select -p >/dev/null 2>&1; then
        echo "[install] Xcode Command Line Tools: finish the dialog, then re-run this installer."
        run_cmd xcode-select --install || true
        (( DRY_RUN )) || exit 1
      fi
      ;;
    debian)
      local missing=() pkg wanted=("${APT_PACKAGES[@]}")
      if [[ "$(mise_tool_lines)" == *"node ="* ]]; then
        wanted+=("${APT_BUILD_PACKAGES[@]}")
      fi
      for pkg in "${wanted[@]}"; do
        # Not `dpkg -s`: it succeeds for removed packages that left config files behind.
        [[ "$(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null)" == "installed" ]] || missing+=("$pkg")
      done
      if (( ${#missing[@]} == 0 )); then
        echo "[skip] apt packages already installed"
        return 0
      fi
      echo "[apt] install ${missing[*]}"
      # --force-confold: keep existing files such as a site-wide /etc/zsh/zshrc;
      # without it dpkg stops to ask, even with a noninteractive frontend.
      if ! { as_root apt-get update \
        && as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
          -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${missing[@]}"; }; then
        FAILED+=("apt packages: ${missing[*]}")
      fi
      ;;
    *)
      echo "[skip] system packages: unsupported platform"
      ;;
  esac
}

install_casks() {
  is_selected_kind brew-cask || return 0
  ensure_homebrew

  local i cask
  for i in "${!T_ID[@]}"; do
    if (( ! T_ON[i] )) || [[ "${T_KIND[$i]}" != "brew-cask" ]]; then
      continue
    fi
    cask="${T_SPEC[$i]}"
    if command -v brew >/dev/null 2>&1 && brew list --cask "$cask" >/dev/null 2>&1; then
      echo "[skip] app already installed: $cask"
    else
      echo "[install] app: $cask"
      run_cmd brew install --cask "$cask" || FAILED+=("app: $cask")
    fi
  done
}

# macOS-only setup scripts from this repo (e.g. system settings).
run_macos_scripts() {
  local i
  for i in "${!T_ID[@]}"; do
    if (( ! T_ON[i] )) || [[ "${T_KIND[$i]}" != "macos-script" ]]; then
      continue
    fi
    echo "[run] ${T_LABEL[$i]}: ${T_SPEC[$i]}"
    run_cmd bash "$REPO_ROOT/${T_SPEC[$i]}" || FAILED+=("${T_LABEL[$i]}")
  done
}

ensure_mise() {
  if [[ -x "$MISE_BIN" ]]; then
    echo "[skip] mise already installed"
    return 0
  fi
  if command -v mise >/dev/null 2>&1; then
    MISE_BIN="$(command -v mise)"
    echo "[skip] mise already installed: $MISE_BIN"
    return 0
  fi

  echo "[install] mise -> $MISE_BIN"
  if (( DRY_RUN )); then
    echo "[dry-run] curl -fsSL https://mise.run | sh"
    return 0
  fi
  curl -fsSL https://mise.run | MISE_INSTALL_PATH="$MISE_BIN" sh
}

# Print the [tools] lines for selected mise items. AI agents go last because
# mise resolves a binary name to the first tool that provides it, and some
# agents bundle their own copies of common tools (cursor-agent ships `rg`).
mise_tool_lines() {
  local pass i spec line key seen=" "
  for pass in tools agents; do
    for i in "${!T_ID[@]}"; do
      if (( ! T_ON[i] )) || [[ "${T_KIND[$i]}" != "mise" ]]; then
        continue
      fi
      if [[ "${T_SECTION[$i]}" == "AI agents" ]]; then
        [[ "$pass" == "agents" ]] || continue
      else
        [[ "$pass" == "tools" ]] || continue
      fi
      spec="${T_SPEC[$i]}"
      while [[ -n "$spec" ]]; do
        line="${spec%%;*}"
        if [[ "$spec" == *";"* ]]; then spec="${spec#*;}"; else spec=""; fi
        line="$(trim "$line")"
        [[ -n "$line" ]] || continue
        # TOML rejects duplicate keys; keep the first entry for each tool.
        key="$(trim "${line%%=*}")"
        [[ "$seen" == *" $key "* ]] && continue
        seen+="$key "
        echo "$line"
      done
    done
  done
}

write_mise_config() {
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/mise-config.XXXXXX")"
  {
    echo "# Generated by dotfiles from tools.conf. Change tools with: dotfiles install"
    echo "# Hand edits are overwritten on the next install; per-project versions go"
    echo "# in that project's mise.toml."
    echo
    echo "[tools]"
    mise_tool_lines
    echo
    echo "[settings]"
    echo "# Read .nvmrc, .python-version, etc. so existing projects just work."
    echo 'idiomatic_version_file_enable_tools = ["node", "python", "go"]'
    echo "# mise skips releases younger than 24h, but cursor-agent's download URL only"
    echo "# serves its newest release, so it would be uninstallable for a day after each one."
    echo 'minimum_release_age_excludes = ["cursor-agent"]'
  } > "$tmp"

  echo "[mise] write $MISE_CONFIG"
  if (( DRY_RUN )); then
    sed 's/^/[dry-run]   /' "$tmp"
    rm -f "$tmp"
    return 0
  fi
  backup_existing "$tmp" "$MISE_CONFIG"
  mkdir -p "$(dirname "$MISE_CONFIG")"
  mv "$tmp" "$MISE_CONFIG"
  chmod 644 "$MISE_CONFIG"
}

install_mise_tools() {
  echo "[mise] install selected tools"
  # Run from $HOME so only the global config applies.
  # One broken upstream release must not stop the shell setup below.
  if ! (cd "$HOME" && run_cmd "$MISE_BIN" install --yes); then
    FAILED+=("mise tools (see the errors above)")
  fi
  run_cmd "$MISE_BIN" reshim || true
}

# macOS already defaults to zsh; Debian defaults to bash.
ensure_zsh_login_shell() {
  [[ "$PLATFORM" == "debian" ]] || return 0
  is_selected loginzsh || return 0

  local user zsh_path current
  user="$(id -un)"
  zsh_path="$(command -v zsh || echo /usr/bin/zsh)"
  current="$(getent passwd "$user" | cut -d: -f7)"
  if [[ "$current" == "$zsh_path" ]]; then
    echo "[skip] login shell already zsh"
    return 0
  fi

  echo "[shell] set login shell for $user to $zsh_path"
  # Without sudo, chsh can still change your own shell (it asks for your password).
  as_root chsh -s "$zsh_path" "$user" || run_cmd chsh -s "$zsh_path" \
    || echo "[warn] could not change login shell; run: chsh -s $zsh_path"
}

clone_if_missing() {
  local repo="$1"
  local target="$2"
  if [[ -d "$target" ]]; then
    echo "[skip] already exists: $target"
  else
    echo "[clone] $repo -> $target"
    run_cmd git clone --depth=1 "$repo" "$target"
  fi
}

# ---------------------------------------------------------------------------
# Dotfile syncing
# ---------------------------------------------------------------------------

# Move an existing file out of the way unless it already matches the repo.
backup_existing() {
  local src="$1"
  local dst="$2"

  if [[ ! -e "$dst" && ! -L "$dst" ]]; then
    return 0
  fi
  if [[ -L "$dst" ]] && [[ "$(readlink "$dst")" == "$src" ]]; then
    return 0
  fi
  if [[ ! -L "$dst" ]] && diff -rq "$src" "$dst" >/dev/null 2>&1; then
    return 0
  fi

  local backup="$BACKUP_DIR/${dst#"$HOME"/}"
  run_cmd mkdir -p "$(dirname "$backup")"
  run_cmd mv "$dst" "$backup"
  echo "[backup] $dst -> $backup"
}

link_file() {
  local src="$1"
  local dst="$2"
  run_cmd mkdir -p "$(dirname "$dst")"
  # ln -sfn would create the link inside an existing real directory.
  if [[ -d "$dst" && ! -L "$dst" ]]; then
    run_cmd rm -rf "$dst"
  fi
  run_cmd ln -sfn "$src" "$dst"
  echo "[link] $dst -> $src"
}

copy_item() {
  local src="$1"
  local dst="$2"
  run_cmd mkdir -p "$(dirname "$dst")"

  # A symlink left by --link mode would make cp copy the file onto itself.
  if [[ -L "$dst" ]]; then
    run_cmd rm -f "$dst"
  fi

  if [[ -d "$src" ]]; then
    run_cmd rm -rf "$dst"
    run_cmd cp -R "$src" "$dst"
  else
    run_cmd cp -f "$src" "$dst"
  fi

  echo "[copy] $dst <- $src"
}

sync_item() {
  local src="$1"
  local dst="$2"
  MANAGED+=("$dst")
  backup_existing "$src" "$dst"
  if [[ "$INSTALL_MODE" == "copy" ]]; then
    copy_item "$src" "$dst"
  else
    link_file "$src" "$dst"
  fi
}

sync_dotfiles() {
  sync_item "$REPO_ROOT/.zshrc" "$HOME/.zshrc"
  sync_item "$REPO_ROOT/.zprofile" "$HOME/.zprofile"
  sync_item "$REPO_ROOT/.zshenv" "$HOME/.zshenv"
  sync_item "$REPO_ROOT/.profile" "$HOME/.profile"
  sync_item "$REPO_ROOT/.bash_profile" "$HOME/.bash_profile"
  sync_item "$REPO_ROOT/.bashrc" "$HOME/.bashrc"
  sync_item "$REPO_ROOT/.zshrc.d" "$HOME/.zshrc.d"
  sync_item "$REPO_ROOT/bin/dotfiles" "$HOME/.local/bin/dotfiles"

  sync_item "$REPO_ROOT/.config/ghostty/config" "$HOME/.config/ghostty/config"
  sync_item "$REPO_ROOT/.config/zellij/config.kdl" "$HOME/.config/zellij/config.kdl"
  sync_item "$REPO_ROOT/.config/starship.toml" "$HOME/.config/starship.toml"
  sync_item "$REPO_ROOT/.config/git/config" "$HOME/.config/git/config"
  sync_item "$REPO_ROOT/.config/git/ignore" "$HOME/.config/git/ignore"

  # One set of agent instructions shared by every AI coding agent.
  sync_item "$REPO_ROOT/.config/ai/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  sync_item "$REPO_ROOT/.config/ai/AGENTS.md" "$HOME/.codex/AGENTS.md"
  sync_item "$REPO_ROOT/.config/ai/AGENTS.md" "$HOME/.gemini/GEMINI.md"
  sync_item "$REPO_ROOT/.config/ai/AGENTS.md" "$HOME/.config/opencode/AGENTS.md"

  ensure_secrets_template
  ensure_user_gitconfig

  # Lets the `dotfiles` command find this checkout.
  echo "[state] $STATE_DIR/repo"
  if (( ! DRY_RUN )); then
    mkdir -p "$STATE_DIR"
    echo "$REPO_ROOT" > "$STATE_DIR/repo"
    printf '%s\n' "${MANAGED[@]}" > "$STATE_DIR/managed-files"
  fi
}

# `git config --global` writes to ~/.gitconfig only if it exists; otherwise it
# writes into ~/.config/git/config, which is linked into this repo.
ensure_user_gitconfig() {
  [[ -e "$HOME/.gitconfig" ]] && return 0
  echo "[create] $HOME/.gitconfig"
  (( DRY_RUN )) && return 0
  cat > "$HOME/.gitconfig" <<'EOF'
# Your own git settings (name, email, signing). Shared defaults live in
# ~/.config/git/config from the dotfiles repo.
EOF
}

# Untracked, owner-only file for API keys. Never overwritten.
ensure_secrets_template() {
  local secrets="$HOME/.config/ai/secrets.env"
  [[ -e "$secrets" ]] && return 0

  echo "[create] $secrets (chmod 600)"
  (( DRY_RUN )) && return 0
  mkdir -p "$(dirname "$secrets")"
  (
    umask 077
    cat > "$secrets" <<'EOF'
# API keys for AI tools. Not tracked by the dotfiles repo; keep it chmod 600.
# Loaded into every zsh/bash session. Uncomment what you use.
# ANTHROPIC_API_KEY=
# OPENAI_API_KEY=
# GEMINI_API_KEY=
EOF
  )
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

load_catalog

if (( LIST_ONLY )); then
  list_catalog
  exit 0
fi

echo "[platform] $PLATFORM"

if (( INSTALL_PACKAGES )); then
  init_selection
  if (( INTERACTIVE )); then
    if have_tty; then
      choose_tools
    else
      echo "[tools] no terminal for the menu; using saved selection or defaults (pass --tools/--all to choose)"
    fi
  fi
  print_selection
  # Save now, so a re-run after a failed step starts from these choices.
  save_selection

  install_system_packages
fi

sync_dotfiles

if (( INSTALL_PACKAGES )); then
  if is_selected_kind mise; then
    write_mise_config
    ensure_mise
    install_mise_tools
  elif [[ -e "$MISE_CONFIG" ]]; then
    # Everything was unticked: keep the config in step, so mise stops offering the tools.
    write_mise_config
  else
    echo "[skip] mise: no tools selected"
  fi
  install_casks
  run_macos_scripts

  if is_selected omz; then
    clone_if_missing "https://github.com/ohmyzsh/ohmyzsh.git" "$HOME/.oh-my-zsh"
    clone_if_missing "https://github.com/Aloxaf/fzf-tab.git" "$HOME/.oh-my-zsh/custom/plugins/fzf-tab"
    clone_if_missing "https://github.com/zsh-users/zsh-autosuggestions.git" "$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
    clone_if_missing "https://github.com/zsh-users/zsh-syntax-highlighting.git" "$HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting"
  fi

  ensure_zsh_login_shell
fi

if (( SELF_DESTRUCT )); then
  case "$REPO_ROOT" in
    ""|"/"|"$HOME")
      echo "Refusing to delete unsafe path: '$REPO_ROOT'"
      exit 1
      ;;
  esac
  run_cmd rm -rf "$REPO_ROOT"
  echo "[cleanup] removed repo: $REPO_ROOT"
fi

# Cached shell integrations (see _cached_init in .zshrc.d/env.zsh) may now be stale.
run_cmd rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/init"

# First-run questions (git name and email, GitHub sign-in), only when someone
# is at the keyboard. It asks nothing once those are set.
if (( INSTALL_PACKAGES && INTERACTIVE && ! DRY_RUN && ! SELF_DESTRUCT )) && have_tty; then
  bash "$REPO_ROOT/bin/dotfiles" onboard || true
fi

echo ""
if (( ${#FAILED[@]} )); then
  echo "Setup finished with errors in:"
  printf '  - %s\n' "${FAILED[@]}"
  echo "Fix or deselect those, then re-run: dotfiles install --yes"
  exit 1
fi
if (( DRY_RUN )); then
  echo "Dry run complete. No changes were made."
else
  echo "Setup complete."
fi
echo "Open a new terminal (or run: exec zsh) to load the new config."
echo "Next: sign in to any AI tools you picked and run: dotfiles doctor"
echo "Git name, email or GitHub sign-in still missing? Run: dotfiles onboard"
