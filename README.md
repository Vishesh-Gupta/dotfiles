# Dotfiles

[![CI](https://github.com/Vishesh-Gupta/dotfiles/actions/workflows/ci.yml/badge.svg)](https://github.com/Vishesh-Gupta/dotfiles/actions/workflows/ci.yml)

One command to set up a new machine, **macOS or Debian/Ubuntu**. Pick your tools from a menu (nothing is installed unless you tick it) and get the same shell, CLI tools and AI agents everywhere, including servers and containers where you run as root.

## Set up a new machine

```sh
curl -fsSL https://raw.githubusercontent.com/Vishesh-Gupta/dotfiles/main/scripts/bootstrap.sh | bash
```

or, where only `wget` is available:

```sh
wget -qO- https://raw.githubusercontent.com/Vishesh-Gupta/dotfiles/main/scripts/bootstrap.sh | bash
```

This puts the dotfiles in `~/.dotfiles` and opens the tool menu:

```text
Dotfiles setup: choose what to install
↑/↓ move · space toggle · r recommended · a all · n none · enter install · q quit
Only what you tick is installed. The zsh config files are always linked.

Shell
> [ ] fzf (fuzzy finder: Ctrl-T, Ctrl-R)
  [ ] fd (find files)
  [ ] ripgrep (search in files, rg)
  ...
  [ ] Oh My Zsh + fzf-tab, suggestions, highlighting
  [ ] Make zsh the login shell
AI agents
  [ ] Claude Code
  [ ] OpenAI Codex CLI
  ...
```

Every box starts empty. Press `r` to tick the recommended set, then adjust. Later runs start from your last choice.

Press Enter and it installs what you ticked, then asks for your git name and email and offers to sign you in to GitHub (only what is still missing). Open a new terminal, sign in to your AI tools, and run `dotfiles doctor`.

Skip the menu with installer options after `bash -s --`:

```sh
curl -fsSL .../bootstrap.sh | bash -s -- --all                  # everything
curl -fsSL .../bootstrap.sh | bash -s -- --recommended          # the recommended set
curl -fsSL .../bootstrap.sh | bash -s -- --yes                  # your last selection (nothing on a new machine)
curl -fsSL .../bootstrap.sh | bash -s -- --tools claude,node,go # exactly these (see: dotfiles list)
curl -fsSL .../bootstrap.sh | bash -s -- --dry-run              # preview only
```

## The `dotfiles` command

After setup, manage the machine like Homebrew:

| Command | What it does |
| --- | --- |
| `dotfiles install` | Open the menu again to add or remove tools |
| `dotfiles update` | Pull the latest dotfiles and re-apply your selection |
| `dotfiles upgrade` | Upgrade every tool, AI agent and zsh plugin (`mise upgrade`, `rustup update`, Oh My Zsh and plugins) |
| `dotfiles onboard` | Set your git name and email and sign in to GitHub (`gh auth login`, which can also create and upload an SSH key). Asks only what is missing; runs by itself at the end of a menu install |
| `dotfiles doctor` | Check tools, linked config files, login shell, git identity, GitHub sign-in and that the API key file is private. `[warn]` lines are advice; a `[fail]` line makes it exit 1 |
| `dotfiles list` | Show the tool catalog |
| `dotfiles dir` | Print where the dotfiles live (`~/.dotfiles`) |

## How it works

| Layer | macOS | Debian / Ubuntu |
| --- | --- | --- |
| Base system (needed by the dotfiles themselves) | Command Line Tools (git) | apt: `zsh`, `git`, `curl`, `unzip`, `ca-certificates`; `build-essential` and `python3` only if you pick a Node.js tool (sudo only if not root) |
| CLI tools, runtimes (incl. Rust via rustup), AI agents | **mise** | **mise** (same versions) |
| Desktop apps | Homebrew casks (only if you pick one) | n/a |
| System settings | [`scripts/macos-defaults.sh`](scripts/macos-defaults.sh) (only if you tick it) | n/a |

- **Nothing is preinstalled.** With no selection the installer only links the config files; mise, Oh My Zsh and the login-shell change are installed only when you tick something that needs them.
- **[`tools.conf`](tools.conf)** is the catalog behind the menu. Each line is a tool id, section, label, whether it is in the recommended set (`rec`/`off`) and how to install it. To add a tool, add a line, then run `dotfiles install`.
- The installer turns your selection into `~/.config/mise/config.toml`, and mise installs prebuilt binaries into `~/.local/share/mise` without sudo.
- Your selection is saved in `~/.config/dotfiles/selected-tools`, so the menu starts from your last choice and `dotfiles update` re-applies it.
- Existing dotfiles that differ from the repo are moved to `~/.dotfiles-backup/<timestamp>/` before being replaced.

### macOS settings

Tick **macOS settings** in the menu to apply these. Re-running changes nothing that is already set, and each change prints the previous value.

- **Keyboard:** fast key repeat (after you log out and back in); holding a key repeats it.
- **Typing:** no autocorrect, auto-capitalisation, smart quotes, smart dashes or double-space period.
- **Finder:** hidden files, file extensions, path bar and status bar shown; folders first; search the current folder; no extension-change warning; no `.DS_Store` on network and USB drives.
- **Dock:** auto-hide, no recent apps, Spaces keep their order.
- **Screenshots:** saved to `~/Screenshots`.

## What's in the menu

Run `dotfiles list` for the full catalog. Entries marked **rec** are the recommended set (`r` in the menu, or `--recommended`); nothing is ticked for you.

| Section | Tools |
| --- | --- |
| Shell | fzf, fd, ripgrep, bat, eza, zoxide, Starship, delta, Oh My Zsh with fzf-tab, autosuggestions and syntax highlighting, zsh as login shell (**rec**, each its own checkbox) |
| AI agents | Claude Code, Codex, Gemini CLI, Copilot CLI (**rec**); opencode, Cursor agent, Crush, `llm`, aider, Ollama |
| Languages | Node.js LTS, Python + uv + ruff, Rust (**rec**); pnpm, Bun, Deno, Go |
| Git | GitHub CLI (**rec**); lazygit, Jujutsu (`jj`), difftastic (`git dft`), gitleaks, prek |
| Utilities | Neovim, ast-grep, jq + yq, Zellij, bottom, glow, tealdeer (**rec**); yazi (`y`), atuin, sd + xh, watchexec, fastfetch, age + sops, just, direnv, dust + duf, hyperfine, shellcheck + shfmt + actionlint |
| Cloud | Terraform, kubectl + helm + k9s, AWS CLI, lazydocker + dive |
| Apps (macOS) | Ghostty, JetBrains Mono Nerd Font (**rec**); Claude, ChatGPT, Cursor, VS Code, Zed, OrbStack, Raycast, Rectangle |
| System (macOS) | macOS settings (see below) |

## AI setup

- **Agents in the menu:** Claude Code, Codex, Gemini CLI, Copilot CLI, opencode, Cursor agent, Crush, `llm` and aider, plus Ollama for running models locally. On macOS you can also pick the Claude and ChatGPT desktop apps.
- **Shared instructions:** [`.config/ai/AGENTS.md`](.config/ai/AGENTS.md) is linked to `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md` and `~/.config/opencode/AGENTS.md`, so every agent follows the same rules. Edit it once.
- **API keys:** go in `~/.config/ai/secrets.env`, which is created as an empty `chmod 600` template and never tracked. zsh and bash load it. Most agents also support browser sign-in.
- **Agents see your tools:** AI agents and editors run commands in non-interactive shells. `~/.zshenv`, `~/.profile` and `~/.bashrc` put mise's shims on `PATH`, so agents get the same `rg`, `node` and `python` as your terminal.
- **`ai-doctor`:** shows installed agents and which API keys are set.

## Shell

- **Always linked:** the zsh, bash and git config files. Each feature below switches on only when its tool is installed, so an untouched menu leaves you with plain zsh plus aliases, history settings and completion.
- **Editor:** Neovim, if ticked, becomes `$EDITOR` (then vim, then vi).
- **Fast start:** the shell setup printed by starship, zoxide, fzf and direnv is cached in `~/.cache/dotfiles/init` and rebuilt when a tool changes. Delete that directory if a tool's key bindings or prompt ever look stale.
- **Completion:** `dotfiles <Tab>` completes its commands and options.
- **fzf:** `Ctrl-T` finds files (with a `bat` preview), `Alt-C` jumps to a directory (with an `eza` tree preview), `Ctrl-R` searches history, and `**<Tab>` gives fuzzy path completion.
- **eza:** `ls`, `la`, `ll` (git status, relative times), `lt` (tree).
- **zoxide:** `cd` learns your directories; `cd foo` jumps to the best match.
- **git + delta:** highlighted diffs, `diff3` conflicts, `pull --rebase` with autostash, auto upstream on first push, pruning on fetch. Keep your name and email in `~/.gitconfig` (created empty by the installer, so `git config --global` writes there and not into this repo).
- **mise:** per-project versions from `mise.toml`, `.nvmrc`, `.python-version`, `.go-version`.
- **History:** 100k entries shared across shells, with no duplicates. Commands starting with a space are not saved.
- **atuin** (if ticked): takes over `Ctrl-R` with searchable, syncable history; the up arrow is unchanged.
- **Helpers:** `view <file>`, `git-cleanup` (asks first), `tfinit`, `bench-shell`, `y` (yazi, leaves you in the directory you browsed to).
- **Machine-specific settings:** put them in `~/.zshrc.local` (not tracked).

## Repository layout

- `scripts/bootstrap.sh`: the one-liner entrypoint (curl or wget, then git clone or tarball)
- `scripts/install.sh`: menu and installer (works with macOS's built-in bash 3.2)
- `scripts/macos-defaults.sh`: optional macOS system settings
- `tools.conf`: tool catalog
- `bin/dotfiles`: the `dotfiles` command
- `.zshrc`, `.zshrc.d/*.zsh`: zsh config split by concern
- `.zshenv`, `.zprofile`, `.profile`, `.bash_profile`, `.bashrc`: `PATH` for every shell
- `.config/`: git, Starship, Ghostty, Zellij and shared AI agent instructions

## Testing

```sh
./scripts/test.sh          # catalog, generated config, menu (via a pty), bootstrap, installs into a temp $HOME, doctor, onboard
./scripts/security-scan.sh # shellcheck + advisory scan for risky shell patterns
```

## CI and updates

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on every pull request, on pushes to `main`, weekly (Monday) and on demand:

| Job | Checks |
| --- | --- |
| `lint` | jactionlint for workflows, shellcheck and the risky-pattern scan |
| `test` | `scripts/test.sh` on Ubuntu and on macOS with the system bash 3.2 |
| `full-install` | the real installer on macOS, Ubuntu (`--all`) and a root Debian container, run twice, then every tool checked from zsh and login bash; on macOS also the settings script |
| `bootstrap` | the documented `wget \| bash` one-liner against the branch |

Actions are pinned to commit SHAs. [Dependabot](.github/dependabot.yml) proposes updates weekly, grouped into one PR, after a 7-day cooldown. CLI tools and AI agents track `latest` through mise instead, so the weekly CI run is what catches an upstream release that breaks the setup.

## Security notes

- Read `scripts/bootstrap.sh` before piping it to bash.
- Keep secrets in `~/.config/ai/secrets.env` or `~/.zshrc.local`, never in this repo.
