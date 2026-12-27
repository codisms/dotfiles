# shellcheck shell=bash

git() {
  # Detect `git clean ...` or `git -C <dir> clean ...`
  local args=("$@")
  local i=0
  local subcmd_idx=-1

  while ((i < ${#args[@]})); do
    case "${args[$i]}" in
      -C | -c | --git-dir | --work-tree | --namespace | --super-prefix | --config-env)
        ((i += 2))
        ;;
      --git-dir=* | --work-tree=* | --namespace=* | --super-prefix=* | --config-env=* | -*)
        ((i += 1))
        ;;
      *)
        subcmd_idx=$i
        break
        ;;
    esac
  done

  if ((subcmd_idx >= 0)) && [[ "${args[$subcmd_idx]}" == "clean" ]]; then
    local pre_args=("${args[@]:0:$subcmd_idx}")
    local post_args=("${args[@]:$((subcmd_idx + 1))}")

    local clean_excludes=(
      # Environment & secrets (Node, Bun, Python, Docker, etc.)
      ".env"
      "**/.env"
      ".env.*"
      "**/.env.*"
      "!.env.example"
      "!**/.env.example"
      "!.env.template"
      "!**/.env.template"
      "!.env.sample"
      "!**/.env.sample"

      # mise (local tool versions & env vars)
      ".mise.local.toml"
      "**/.mise.local.toml"
      "mise.local.toml"
      "**/mise.local.toml"
      ".mise.*.toml"
      "**/.mise.*.toml"
      "mise.*.toml"
      "**/mise.*.toml"

      # Node / Bun / Nodemon / Python local config overrides
      ".npmrc"
      "**/.npmrc"
      "bunfig.toml"
      "**/bunfig.toml"
      "nodemon.json"
      "**/nodemon.json"
      ".python-version"
      "**/.python-version"
      ".node-version"
      "**/.node-version"
      ".tool-versions"
      "**/.tool-versions"

      # Local IDE / AI assistant workspace settings
      ".vscode/"
      "**/.vscode/"
      ".claude/"
      "**/.claude/"
      "CLAUDE.local.md"
      "**/CLAUDE.local.md"
    )
    local exclude_args=()
    local pat
    for pat in "${clean_excludes[@]}"; do
      exclude_args+=(--exclude="$pat")
    done

    # Skip --interactive if dry-run (-n, --dry-run, or bundled short flag like -nd) is passed
    local is_dry_run=0
    local arg
    for arg in "${post_args[@]}"; do
      [[ "$arg" == "--" ]] && break
      if [[ "$arg" == "--dry-run" ]] || [[ "$arg" =~ ^-[a-zA-Z]*n[a-zA-Z]*$ ]]; then
        is_dry_run=1
        break
      fi
    done

    local mode_args=()
    ((!is_dry_run)) && mode_args=(--interactive)

    command git "${pre_args[@]}" clean "${mode_args[@]}" "${exclude_args[@]}" "${post_args[@]}"
    return $?
  fi

  # Only intercept `git submodule <ls|list|rm|purge|clean> ...`
  if [[ "${1:-}" != "submodule" ]] || [[ ! "${2:-}" =~ ^(ls|list|rm|purge|clean)$ ]]; then
    command git "$@"
    return $?
  fi

  local subcmd="$2"
  shift 2

  local repo_root
  repo_root=$(command git rev-parse --show-toplevel 2> /dev/null) || {
    echo "Error: Not inside a Git repository." >&2
    return 1
  }

  local git_dir
  git_dir=$(command git rev-parse --absolute-git-dir 2> /dev/null) || return 1
  local gitmodules="$repo_root/.gitmodules"

  if [[ ! -f "$gitmodules" ]]; then
    echo "Error: .gitmodules not found in $repo_root" >&2
    return 1
  fi

  case "$subcmd" in
    ls | list)
      if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
        echo "Usage: git submodule $subcmd"
        return 0
      fi

      command git config --file "$gitmodules" --get-regexp '^submodule\..*\.(path|url)$' | awk '
        {
          key = $1
          val = substr($0, length($1) + 2)
          if (key ~ /\.path$/) {
            sub(/^submodule\./, "", key)
            sub(/\.path$/, "", key)
            path[key] = val
            order[++n] = key
          } else if (key ~ /\.url$/) {
            sub(/^submodule\./, "", key)
            sub(/\.url$/, "", key)
            sub(/^https?:\/\/[^\/]+\//, "", val)
            sub(/^git@[^:]+:/, "", val)
            sub(/\.git$/, "", val)
            url[key] = val
          }
        }
        END {
          print "NAME\tREPO\tPATH"
          for (i = 1; i <= n; i++) {
            name = order[i]
            print name "\t" url[name] "\t" path[name]
          }
        }
      ' | column -t -s $'\t'
      return 0
      ;;

    clean)
      if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
        echo "Usage: git submodule clean"
        return 0
      fi

      local line key sub_path old_name new_name old_parent clean_path slashes depth rel_prefix i
      local entries=()
      while IFS= read -r line; do
        [[ -n "$line" ]] && entries+=("$line")
      done < <(command git config --file "$gitmodules" --get-regexp '^submodule\..*\.path$')

      for line in "${entries[@]}"; do
        key="${line%% *}"
        sub_path="${line#* }"

        old_name="${key#submodule.}"
        old_name="${old_name%.path}"
        new_name="$(basename "$sub_path")"

        if [[ "$old_name" == "$new_name" ]]; then
          echo "Skipping '$old_name' (already named '$new_name')"
          continue
        fi

        if command git config --file "$gitmodules" --get "submodule.$new_name.path" > /dev/null 2>&1; then
          echo "Warning: '$new_name' already exists in .gitmodules. Skipping '$old_name'."
          continue
        fi

        echo "Renaming '$old_name' -> '$new_name' (path: $sub_path)"

        command git config --file "$gitmodules" --rename-section "submodule.$old_name" "submodule.$new_name"
        command git config --remove-section "submodule.$old_name" 2> /dev/null || true

        if [[ -d "$git_dir/modules/$old_name" ]]; then
          mkdir -p "$(dirname "$git_dir/modules/$new_name")"
          mv "$git_dir/modules/$old_name" "$git_dir/modules/$new_name"

          old_parent="$(dirname "$git_dir/modules/$old_name")"
          if [[ "$old_parent" != "$git_dir/modules" ]]; then
            rmdir -p "$old_parent" 2> /dev/null || true
          fi

          clean_path="${sub_path#./}"
          clean_path="${clean_path%/}"
          slashes="${clean_path//[^\/]/}"
          depth=$((${#slashes} + 1))

          rel_prefix=""
          for ((i = 0; i < depth; i++)); do
            rel_prefix+="../"
          done

          if [[ -f "$repo_root/$sub_path/.git" ]]; then
            printf 'gitdir: %s.git/modules/%s\n' "$rel_prefix" "$new_name" > "$repo_root/$sub_path/.git"
          fi
        fi

        command git submodule sync -- "$repo_root/$sub_path"
      done

      echo "Done! Review changes with 'git diff .gitmodules' and commit when ready."
      return 0
      ;;

    rm | purge)
      local do_commit=0
      local targets=()

      while [[ $# -gt 0 ]]; do
        case "$1" in
          -c | --commit)
            do_commit=1
            shift
            ;;
          -h | --help)
            echo "Usage: git submodule $subcmd [-c|--commit] <name-or-path>..."
            return 0
            ;;
          --)
            shift
            targets+=("$@")
            break
            ;;
          -*)
            echo "Error: Unknown option: $1" >&2
            return 1
            ;;
          *)
            targets+=("$1")
            shift
            ;;
        esac
      done
      if [[ ${#targets[@]} -eq 0 ]]; then
        echo "Error: Missing submodule name or path." >&2
        echo "Usage: git submodule $subcmd [-c|--commit] <name-or-path>..." >&2
        return 1
      fi

      local cwd_prefix
      cwd_prefix=$(command git rev-parse --show-prefix 2> /dev/null || true)

      local input sub_path module norm_rel
      for input in "${targets[@]}"; do
        sub_path=$(command git config --file "$gitmodules" --get "submodule.${input}.path" 2> /dev/null || true)
        if [[ -n "$sub_path" ]]; then
          module="$input"
        else
          norm_rel="${input%/}"
          [[ "$norm_rel" == "$repo_root/"* ]] && norm_rel="${norm_rel#"$repo_root"/}"
          [[ "$norm_rel" != /* && -n "$cwd_prefix" && "$norm_rel" != "$cwd_prefix"* ]] && norm_rel="${cwd_prefix}${norm_rel}"
          norm_rel="${norm_rel#./}"

          module=$(command git config --file "$gitmodules" --get-regexp '^submodule\..*\.path$' \
            | awk -v p="$norm_rel" '$2 == p { sub(/^submodule\./, "", $1); sub(/\.path$/, "", $1); print $1; exit }')
          sub_path="$norm_rel"
        fi

        if [[ -z "$module" || -z "$sub_path" ]]; then
          echo "Error: Could not find submodule matching '$input' in .gitmodules." >&2
          return 1
        fi

        echo "Removing submodule '${module}' from '${sub_path}'"

        command git submodule deinit --force -- "$repo_root/$sub_path" 2> /dev/null || true
        command git rm --force -- "$repo_root/$sub_path" || return 1
        rm -rf "$git_dir/modules/$module"

        if ((do_commit)); then
          command git commit --message="Remove submodule ${module}"
        fi
      done
      return 0
      ;;
  esac
}

# ==============================================================================
# Tab Completions (Zsh & Bash)
# ==============================================================================

if [[ -n "${ZSH_VERSION:-}" ]]; then
  _git-submodule() {
    local -a subcmds
    # shellcheck disable=SC2034
    subcmds=(
      'ls:List submodules with logical name, repository, and path'
      'list:Alias for ls'
      'rm:Remove submodule from .gitmodules, index, worktree, and .git/modules'
      'purge:Alias for rm'
      'clean:Rename submodule logical names to match their folder basename'
      'add:Add a submodule to the repository'
      'status:Show the status of submodules'
      'init:Initialize submodules in .git/config'
      'deinit:Unregister submodules'
      'update:Update registered submodules'
      'set-branch:Set default branch for a submodule'
      'set-url:Set URL for a submodule'
      'summary:Show commit summary of submodules'
      'foreach:Evaluate a shell command in each checked-out submodule'
      'sync:Synchronize submodules remote URL configuration'
      'absorbgitdirs:Move git directories of submodules into superproject'
    )

    if ((CURRENT == 2)); then
      _describe -t subcommands 'submodule command' subcmds
      return
    fi

    # shellcheck disable=SC1087,SC2154,SC2195
    case "$words[2]" in
      ls | list | clean)
        _arguments '(-h --help)'{-h,--help}'[Show help message]'
        ;;
      rm | purge)
        local repo_root
        repo_root=$(command git rev-parse --show-toplevel 2> /dev/null)
        local -a targets
        if [[ -n "$repo_root" && -f "$repo_root/.gitmodules" ]]; then
          # shellcheck disable=SC2206,SC2296
          targets=(${(f)"$(command git config --file "$repo_root/.gitmodules" --get-regexp '^submodule\..*\.path$' 2> /dev/null | awk '
            {
              key = $1
              val = substr($0, length($1) + 2)
              sub(/^submodule\./, "", key)
              sub(/\.path$/, "", key)
              print key
              if (val != key) print val
            }
          ')"})
        fi
        # shellcheck disable=SC2296
        _arguments -s \
          '(-c --commit)'{-c,--commit}'[Commit the submodule removal]' \
          '(-h --help)'{-h,--help}'[Show help message]' \
          "*:submodule name or path:(${(j: :)${(@q)targets}})"
        ;;
      *)
        _files
        ;;
    esac
  }
elif [[ -n "${BASH_VERSION:-}" ]]; then
  _git_submodule_custom() {
    local cur
    cur="${COMP_WORDS[COMP_CWORD]}"

    local subcmd=""
    local i
    for ((i = 1; i < COMP_CWORD; i++)); do
      case "${COMP_WORDS[i]}" in
        git | submodule | -*) continue ;;
        *)
          subcmd="${COMP_WORDS[i]}"
          break
          ;;
      esac
    done

    if [[ -z "$subcmd" ]]; then
      local all_cmds="ls list rm purge clean add status init deinit update set-branch set-url summary foreach sync absorbgitdirs"
      mapfile -t COMPREPLY < <(compgen -W "$all_cmds" -- "$cur")
      return 0
    fi

    case "$subcmd" in
      ls | list | clean)
        mapfile -t COMPREPLY < <(compgen -W "-h --help" -- "$cur")
        return 0
        ;;
      rm | purge)
        if [[ "$cur" == -* ]]; then
          mapfile -t COMPREPLY < <(compgen -W "-c --commit -h --help" -- "$cur")
          return 0
        fi
        local repo_root
        repo_root=$(command git rev-parse --show-toplevel 2> /dev/null)
        if [[ -n "$repo_root" && -f "$repo_root/.gitmodules" ]]; then
          local targets
          targets=$(command git config --file "$repo_root/.gitmodules" --get-regexp '^submodule\..*\.path$' 2> /dev/null | awk '
            {
              key = $1
              val = substr($0, length($1) + 2)
              sub(/^submodule\./, "", key)
              sub(/\.path$/, "", key)
              print key
              if (val != key) print val
            }
          ')
          mapfile -t COMPREPLY < <(compgen -W "$targets" -- "$cur")
        fi
        return 0
        ;;
      *)
        if declare -F _git_submodule_orig > /dev/null 2>&1; then
          _git_submodule_orig
        fi
        return 0
        ;;
    esac
  }

  if declare -F _git_submodule > /dev/null 2>&1 && ! declare -F _git_submodule_orig > /dev/null 2>&1; then
    eval "_git_submodule_orig() $(declare -f _git_submodule | tail -n +2)"
  fi
  _git_submodule() {
    _git_submodule_custom
  }
fi
