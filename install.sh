#!/usr/bin/env bash

# ==============================================================================
# Self-bootstrap when piped via `curl ... | bash -s -- [args]`
# ==============================================================================
if [[ -z "${BASH_SOURCE[0]:-}" || ! -f "${BASH_SOURCE[0]}" ]]; then
  set -euo pipefail

  _REPO="codisms/dotfiles"
  _TARGET_PATH="$HOME/.dotfiles"
  _PREV_ARG=""
  _DEBUG=0

  for _arg in "$@"; do
    if [[ "$_PREV_ARG" == "--target-path" ]]; then
      _TARGET_PATH="$_arg"
      _PREV_ARG=""
      continue
    fi
    case "$_arg" in
      --) break ;;
      --debug) _DEBUG=1 ;;
      --target-path=*) _TARGET_PATH="${_arg#*=}" ;;
      --target-path) _PREV_ARG="$_arg" ;;
    esac
  done

  if ((_DEBUG)); then
    set -x
  fi

  # Expand leading tilde if passed as --target-path=~/my-dotfiles
  _TARGET_PATH="${_TARGET_PATH/#\~/$HOME}"

  if [[ -d "$_TARGET_PATH" ]]; then
    echo "Error: The folder $_TARGET_PATH already exists" >&2
    exit 1
  fi

  echo "Cloning repo $_REPO to ${_TARGET_PATH}..."
  if ! GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=5" git clone "git@github.com:${_REPO}.git" "$_TARGET_PATH" 2> /dev/null; then
    if ! GIT_TERMINAL_PROMPT=0 git clone "https://github.com/${_REPO}.git" "$_TARGET_PATH"; then
      echo "Error: Unable to clone repository" >&2
      rm -rf "$_TARGET_PATH"
      exit 1
    fi
  fi

  export _DOTFILES_CLONED=1
  exec bash "$_TARGET_PATH/setup.sh" "$@"
fi

# ==============================================================================
# Normal on-disk execution (all ./lib/*.sh files are guaranteed to exist)
# ==============================================================================

cd "$(dirname "${BASH_SOURCE[0]}")"

source "./lib/DefaultScriptInit.sh"
source "./lib/Echoc.sh"
source "./lib/Arguments.sh"
source "./lib/Symlink.sh"
source "./lib/Profile.sh"
source "./lib/UninstallGenerator.sh"
source "./lib/Shell.sh"

NO_UNINSTALLER=0
SYMLINK_ARGS=()
POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) shift ;;
    --target-path)
      Arguments::get_value TARGET_PATH "$1" "${2-}" > /dev/null
      shift 2
      ;;
    --no-backup)
      SYMLINK_ARGS+=("$1")
      shift
      ;;
    --no-uninstall | --no-uninstaller)
      NO_UNINSTALLER=1
      shift
      ;;
    --)
      shift
      POSITIONAL_ARGS+=("$@")
      break
      ;;
    -*)
      echoc :error: "Unknown option: $1"
      exit 1
      ;;
    *)
      POSITIONAL_ARGS+=("$1")
      shift
      ;;
  esac
done

set -- "${POSITIONAL_ARGS[@]}"

cd "$SCRIPT_DIR"

if [[ -d .git && -f .gitmodules ]]; then
  echoc :header: "Downloading submodules"
  if ! git submodule update --init --recursive --remote --force --depth 1; then
    echoc :error: "Error downloading submodules"
    exit 1
  fi
fi

REMOVE_FOLDER="${_DOTFILES_CLONED:-0}"
unset _DOTFILES_CLONED

######################################################################################################################
# Begin configuration

export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

mkdir -p "$XDG_CONFIG_HOME"
mkdir -p "$XDG_DATA_HOME"
mkdir -p "$XDG_STATE_HOME"
mkdir -p "$XDG_CACHE_HOME"

((!NO_UNINSTALLER)) && UninstallGenerator::init

# Queue repository removal first so LIFO executes it last during uninstall
if ((REMOVE_FOLDER)); then
  UninstallGenerator::add_step "deep_rm \"$SCRIPT_DIR\""
  UninstallGenerator::write_steps "Removing dotfiles repository"
fi

echoc :header: "Configuring dotfiles"

echoc :subheader: "Creating symlinks"
Symlink::create config/zsh/.zshenv "$HOME/.zshenv" "${SYMLINK_ARGS[@]}"
Symlink::create config/zsh "$XDG_CONFIG_HOME/zsh" "${SYMLINK_ARGS[@]}"
UninstallGenerator::rename "$HOME/.zprofile" "$HOME/.zprofile.orig"
UninstallGenerator::rename "$HOME/.zshrc" "$HOME/.zshrc.orig"

Symlink::create bashrc "$HOME/.bashrc" "${SYMLINK_ARGS[@]}"
Symlink::create bash_profile "$HOME/.bash_profile" "${SYMLINK_ARGS[@]}"
Symlink::create inputrc "$XDG_CONFIG_HOME/readline/inputrc" "${SYMLINK_ARGS[@]}"
UninstallGenerator::rename "$HOME/.inputrc" "$HOME/.inputrc.orig"

Symlink::create config/gitconfig "$XDG_CONFIG_HOME/git/config" "${SYMLINK_ARGS[@]}"
Symlink::create config/gitignore "$XDG_CONFIG_HOME/git/ignore" "${SYMLINK_ARGS[@]}"

Symlink::create config/psqlrc "$XDG_CONFIG_HOME/pg/psqlrc" "${SYMLINK_ARGS[@]}"
mkdir -p "$XDG_STATE_HOME/pg"

Symlink::create config/dust.toml "$XDG_CONFIG_HOME/dust/config.toml" "${SYMLINK_ARGS[@]}"

Symlink::create config/fdignore "$XDG_CONFIG_HOME/fd/ignore" "${SYMLINK_ARGS[@]}"

Symlink::create config/ripgreprc "$XDG_CONFIG_HOME/ripgrep/ripgreprc" "${SYMLINK_ARGS[@]}"

UninstallGenerator::write_steps "Removing symlinks"

UninstallGenerator::add_step "deep_rm \"$XDG_STATE_HOME/pg\""
UninstallGenerator::add_step "deep_rm \"$XDG_STATE_HOME/bash\""
UninstallGenerator::add_step "deep_rm \"$XDG_STATE_HOME/zsh\""
UninstallGenerator::add_step "deep_rm \"$XDG_DATA_HOME/zsh\""
UninstallGenerator::add_step "deep_rm \"$XDG_CACHE_HOME/shell\""

UninstallGenerator::write_steps "Removing state directories"

######################################################################################################################
# Setting up profile scripts

echoc :subheader: "Setting up profile scripts"

Profile::add_env "
# shellcheck shell=bash

export PATH=\"\${PATH}:${SCRIPT_DIR}/bin\"

# Add custom dotfiles manpages while preserving default system/Homebrew MANPATH
if [[ -d \"${SCRIPT_DIR}/man\" ]]; then
  export MANPATH=\"${SCRIPT_DIR}/man:\${MANPATH:-}\"
fi

# Load custom dotfiles Zsh completions
if [[ -n \"\${ZSH_VERSION:-}\" && -d \"${SCRIPT_DIR}/completions/zsh\" ]]; then
  fpath=(\"${SCRIPT_DIR}/completions/zsh\" \$fpath)
fi

# Dynamic lazy-loading for custom Bash completions (looks inside \$BASH_COMPLETION_USER_DIR/completions)
if [[ -n \"\${BASH_VERSION:-}\" && -d \"${SCRIPT_DIR}/completions/bash/completions\" ]]; then
  export BASH_COMPLETION_USER_DIR=\"${SCRIPT_DIR}/completions/bash\"
fi
" "00.dotfiles.bin-path.sh"

Profile::add_env_symlink "config/profile/env" "dotfiles"
Profile::add_rc_symlink "config/profile/rc" "dotfiles"

UninstallGenerator::write_steps "Removing profile scripts"

######################################################################################################################
# Begin zsh configuration

echoc :header: "Setting up zsh"

if ! command -v zsh > /dev/null 2>&1; then
  echoc :warning: "Zsh not found; skipping zsh plugin installation."
else
  echoc :subheader: "Installing zsh plugins"

  ZSH_PLUGIN_DIR="$XDG_DATA_HOME/zsh/plugins"
  mkdir -p "$ZSH_PLUGIN_DIR"

  UninstallGenerator::add_step "deep_rm \"$XDG_DATA_HOME/zsh\""
  UninstallGenerator::write_steps "Removing zsh plugins"

  for _zsh_plugin in \
    "jeffreytse/zsh-vi-mode|zsh-vi-mode.plugin.zsh" \
    "zsh-users/zsh-autosuggestions|zsh-autosuggestions.zsh" \
    "zsh-users/zsh-syntax-highlighting|zsh-syntax-highlighting.zsh"; do
    _repo="${_zsh_plugin%%|*}"
    _init="${_zsh_plugin#*|}"
    _dir="$ZSH_PLUGIN_DIR/${_repo##*/}"

    if [[ ! -d "$_dir" ]]; then
      echo "Downloading ${_repo}..."
      _attempt=1
      while true; do
        if GIT_TERMINAL_PROMPT=0 git clone --depth 1 "https://github.com/${_repo}.git" "$_dir"; then
          break
        fi
        rm -rf "$_dir"
        if ((_attempt >= 3)); then
          echoc :error: "Failed to clone ${_repo} after 3 attempts."
          exit 1
        fi
        echoc :warning: "Clone of ${_repo} failed (attempt ${_attempt}/3); retrying in 2s..."
        sleep 2
        ((_attempt++))
      done
      unset _attempt
    fi

    if [[ -f "$_dir/$_init" ]]; then
      zsh -c 'zcompile "$1"' _ "$_dir/$_init" 2> /dev/null || true
    fi
  done
  unset ZSH_PLUGIN_DIR _zsh_plugin _repo _init _dir
fi

######################################################################################################################
# Begin vim configuration

echoc :header: "Setting up vim"

if ! command -v vim > /dev/null 2>&1; then
  echoc :warning: "Vim not found; skipping vim configuration."
elif ! vim -es -u NONE -i NONE -c "if has('patch-9.1.0327') | cquit 0 | else | cquit 1 | endif"; then
  echoc :warning: "Vim is older than 9.1.0327; skipping vim configuration. Please update to 9.1.0327 or higher."
else
  echoc :subheader: "Setting up vim configurations"

  Symlink::create "$SCRIPT_DIR/config/vim" "$XDG_CONFIG_HOME/vim" "${SYMLINK_ARGS[@]}"
  UninstallGenerator::rename "$HOME/.vimrc" "$HOME/.vimrc.orig"
  UninstallGenerator::rename "$HOME/.vim" "$HOME/.vim.orig"

  mkdir -p "$XDG_DATA_HOME/vim" "$XDG_STATE_HOME/vim"

  UninstallGenerator::add_step "deep_rm \"$XDG_STATE_HOME/vim\""
  UninstallGenerator::add_step "deep_rm \"$XDG_DATA_HOME/vim\""

  UninstallGenerator::write_steps "Removing vim config"

  echoc :subheader: "Installing vim extensions"

  if [[ ! -f "$XDG_DATA_HOME/vim/autoload/plug.vim" ]]; then
    echo "Downloading vim-plug..."
    curl -fsSL \
      -A "Mozilla/5.0" \
      --retry 3 \
      --retry-delay 2 \
      --retry-all-errors \
      --connect-timeout 10 \
      --max-time 60 \
      -o "$XDG_DATA_HOME/vim/autoload/plug.vim" \
      --create-dirs \
      "https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim"
  fi

  echo "Installing Vim plugins"
  vim -u "$XDG_CONFIG_HOME/vim/vimrc" -i NONE \
    -c "try | PlugInstall --sync | qa | catch | echoerr v:exception | cquit 1 | endtry" \
    2>&"${_BL_ERR_FD:-2}"

  # CoC configuration
  if ! command -v node > /dev/null 2>&1; then
    echoc :warning: "Node.js not found; skipping CoC extensions. To install later, run :CocUpdateSync in vim."
  else
    echoc :subheader: "Installing CoC extensions"

    vim -u "$XDG_CONFIG_HOME/vim/vimrc" -i NONE \
      -c "try | CocUpdateSync | qa | catch | echoerr v:exception | cquit 1 | endtry" \
      2>&"${_BL_ERR_FD:-2}"

    # Rust: rust-analyzer + rust-src (used by coc-rust-analyzer)
    if command -v rust-analyzer > /dev/null 2>&1; then
      echo "rust-analyzer already installed ($(rust-analyzer --version))."
    elif command -v rustup > /dev/null 2>&1; then
      echo "Installing rust-analyzer and rust-src via rustup"
      rustup component add rust-analyzer rust-src
    else
      echoc :warning: "Unable to install rust-analyzer and rust-src. Rust handling will be affected."
    fi

    # Shell linting & formatting (optional helpers used by coc-sh's bash-language-server)
    if command -v shfmt > /dev/null 2>&1; then
      echo "shfmt already installed."
    else
      echoc :warning: "Could not find shfmt. coc-sh will continue to work but will not format shell files."
    fi

    if command -v shellcheck > /dev/null 2>&1; then
      echo "shellcheck already installed."
    else
      echoc :warning: "Could not find shellcheck. coc-sh will continue to work but will skip inline static analysis warnings on shell files."
    fi
  fi
fi

######################################################################################################################
# Begin tmux configuration

echoc :header: "Setting up tmux"

if ! command -v tmux > /dev/null 2>&1; then
  echoc :warning: "Tmux not found; skipping tmux configuration."
else
  Symlink::create "$SCRIPT_DIR/config/tmux" "$XDG_CONFIG_HOME/tmux" "${SYMLINK_ARGS[@]}"
  UninstallGenerator::rename "$HOME/.tmux.conf" "$HOME/.tmux.conf.orig"
  UninstallGenerator::rename "$HOME/.tmux" "$HOME/.tmux.orig"

  mkdir -p "$XDG_DATA_HOME/tmux/plugins"
  mkdir -p "$XDG_STATE_HOME/tmux/resurrect"

  UninstallGenerator::add_step "deep_rm \"$XDG_DATA_HOME/tmux\""
  UninstallGenerator::add_step "deep_rm \"$XDG_STATE_HOME/tmux\""

  UninstallGenerator::write_steps "Removing tmux config"

  echoc :subheader: "Installing tmux plugins"

  TMUX_PLUGIN_DIR="$XDG_DATA_HOME/tmux/plugins"
  if [[ ! -d "$TMUX_PLUGIN_DIR/tpm" ]]; then
    echo "Downloading TPM..."
    _attempt=1
    while true; do
      if GIT_TERMINAL_PROMPT=0 git clone --depth 1 "https://github.com/tmux-plugins/tpm.git" "$TMUX_PLUGIN_DIR/tpm"; then
        break
      fi
      rm -rf "$TMUX_PLUGIN_DIR/tpm"
      if ((_attempt >= 3)); then
        echoc :error: "Failed to clone TPM after 3 attempts."
        exit 1
      fi
      echoc :warning: "TPM clone failed (attempt ${_attempt}/3); retrying in 2s..."
      sleep 2
      ((_attempt++))
    done
    unset _attempt
  fi

  if [[ -x "$TMUX_PLUGIN_DIR/tpm/bin/install_plugins" ]]; then
    echo "Installing Tmux plugins..."
    TMUX_PLUGIN_MANAGER_PATH="$TMUX_PLUGIN_DIR" "$TMUX_PLUGIN_DIR/tpm/bin/install_plugins"
  fi
  unset TMUX_PLUGIN_DIR
fi

######################################################################################################################
# Finalize

UninstallGenerator::close

# This resets all of the various caches and compiled files
rm -f "$XDG_STATE_HOME/zsh/zcompdump"* "$XDG_CONFIG_HOME/zsh/"*.zwc "$HOME/.zshenv.zwc" "$XDG_CACHE_HOME/shell/"*
if [[ -d "$XDG_CONFIG_HOME/profile" ]]; then
  find -L "$XDG_CONFIG_HOME/profile" -maxdepth 3 -name '*.zwc' -delete 2> /dev/null || true
fi

if [[ "$INTERACTIVE_SHELL" == "zsh" ]]; then
  echo "Please logout and reload your shell or run 'exec zsh -l'"
fi
