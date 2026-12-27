# @file Echoc.sh
# @brief Colorized terminal output helper supporting inline `:tag:` formatting tokens.
# @description Provides the `echoc` function to print formatted and colorized messages using
#   inline `:color:` / `:style:` tokens, semantic message tags (`:error:`, `:warning:`,
#   `:header:`, `:headerline:`, etc.), and `COLOR_MODE` (`auto`, `on`, `off`) / `NO_COLOR` support.
#   Automatically routes messages containing `:error:` or `:warning:` (`:warn:`) to stderr.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__ECHOC_SOURCED:-}" ]] && return 0
readonly __ECHOC_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Arguments.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_ECHOC_USAGE=3 # Invalid token combination (e.g. mixing :headerline: with other tags)

# ------------------------------------------------------------------------------
# ANSI Escape Lookup Table & Cache
# ------------------------------------------------------------------------------
# Reference: https://github.com
# https://ansi.tools
# https://namepad.de

declare -gA _ECHOC_CODES=(
  # Constants
  [reset]=$'\033[0m'
  [nocolor]=$'\033[39;49;22m'
  [nocolorfg]=$'\033[39m'
  [nocolorbg]=$'\033[49m'

  # Foreground Colors
  [red]=$'\033[0;31m'
  [lightred]=$'\033[1;31m'
  [green]=$'\033[0;32m'
  [lightgreen]=$'\033[1;32m'
  [yellow]=$'\033[1;33m'
  [darkyellow]=$'\033[0;33m'
  [orange]=$'\033[0;33m'
  [blue]=$'\033[0;34m'
  [lightblue]=$'\033[1;34m'
  [purple]=$'\033[0;35m'
  [magenta]=$'\033[0;35m'
  [lightpurple]=$'\033[1;35m'
  [lightmagenta]=$'\033[1;35m'
  [cyan]=$'\033[0;36m'
  [lightcyan]=$'\033[1;36m'
  [lightgray]=$'\033[0;37m'
  [lightgrey]=$'\033[0;37m'
  [white]=$'\033[1;37m'
  [black]=$'\033[0;30m'
  [darkgray]=$'\033[1;30m'
  [darkgrey]=$'\033[1;30m'

  # Background Colors
  [redbg]=$'\033[41m'
  [greenbg]=$'\033[42m'
  [yellowbg]=$'\033[43m'
  [bluebg]=$'\033[44m'
  [purplebg]=$'\033[45m'
  [magentabg]=$'\033[45m'
  [cyanbg]=$'\033[46m'
  [whitebg]=$'\033[47m'
  [blackbg]=$'\033[40m'

  # Modifiers
  [bold]=$'\033[1m'
  [bright]=$'\033[1m'
  [nobold]=$'\033[22m'
  [nobright]=$'\033[22m'
  [dim]=$'\033[2m'
  [faint]=$'\033[2m'
  [dark]=$'\033[2m'
  [nodim]=$'\033[22m'
  [nofaint]=$'\033[22m'
  [nodark]=$'\033[22m'
  [italic]=$'\033[3m'
  [noitalic]=$'\033[23m'
  [underline]=$'\033[4m'
  [nounderline]=$'\033[24m'
  [doubleunderline]=$'\033[4:2m'
  [curlyunderline]=$'\033[4:3m'
  [dottedunderline]=$'\033[4:4m'
  [dashedunderline]=$'\033[4:5m'
  [blinking]=$'\033[5m'
  [noblinking]=$'\033[25m'
  [inverse]=$'\033[7m'
  [reverse]=$'\033[7m'
  [noinverse]=$'\033[27m'
  [noreverse]=$'\033[27m'
  [strikethrough]=$'\033[9m'
  [nostrikethrough]=$'\033[29m'

  # Underline Colors
  [redunderline]=$'\033[58;5;1m'
  [greenunderline]=$'\033[58;5;2m'
  [yellowunderline]=$'\033[58;5;3m'
  [blueunderline]=$'\033[58;5;4m'
  [purpleunderline]=$'\033[58;5;5m'
  [magentaunderline]=$'\033[58;5;5m'
  [cyanunderline]=$'\033[58;5;6m'
  [whiteunderline]=$'\033[58;5;7m'
  [nounderlinecolor]=$'\033[59m'

  # Semantic Aliases
  [header]=$'\033[1;34m'          # lightblue
  [heading]=$'\033[1;34m'         # lightblue
  [subheader]=$'\033[1;36m'       # lightcyan
  [subheading]=$'\033[1;36m'      # lightcyan
  [error]=$'\033[0;31m'           # red
  [warning]=$'\033[0;33m'         # darkyellow / orange
  [warn]=$'\033[0;33m'            # darkyellow / orange
  [information]=$'\033[39;49;22m' # nocolor
  [info]=$'\033[39;49;22m'        # nocolor
  [debug]=$'\033[1;30m'           # darkgray

  [reset2]=$'\033[0m'
)

_ECHOC_EQUALS_BAR=""

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Determines whether ANSI color sequences should be emitted based on `COLOR_MODE`
#   (`on`, `off`, or `auto` [default]), target file descriptor TTY status, and `NO_COLOR`.
#
# @arg $1 int Optional target file descriptor (`1` for stdout [default], `2` for stderr).
#
# @exitcode 0 Colors are enabled.
# @exitcode 1 Colors are disabled.
Echoc::private::colors_enabled() {
  local l_fd="${1:-1}"
  local l_mode="${COLOR_MODE:-}"

  # If stderr is being buffered by Error.sh, check the saved original stderr FD
  if [[ "$l_fd" -eq 2 && -n "${_BL_ERR_FD:-}" ]]; then
    l_fd="$_BL_ERR_FD"
  fi

  case "${l_mode,,}" in
    on) return 0 ;;
    off) return 1 ;;
    *)
      if [[ -t "$l_fd" && -z "${NO_COLOR+x}" ]]; then
        return 0
      fi
      return 1
      ;;
  esac
}

# @description Looks up the pre-expanded ANSI escape sequence for a normalized token name
#   (including dynamic 256-color `:color<0-255>[bg]:` and RGB `:rgb(r,g,b)[bg]:` / `:#hex[bg]:`
#   tokens) and assigns it to the caller's nameref variable.
#
# @arg $1 string Name of the destination variable (passed by reference).
# @arg $2 string Lowercase token name (e.g., "red", "color123", "color123bg", "rgb(255,0,128)", "#ff0080bg").
# @arg $3 int Whether colors are enabled (`1` or `0`).
#
# @exitcode 0 Token is a valid ANSI/semantic style code (destination populated or empty if colors off).
# @exitcode 1 Token is not a recognized ANSI/semantic style code.
Echoc::private::get_ansi_code() {
  local -n _echoc_o_code="$1"
  local l_token="$2"
  local l_use_color="${3:-1}"
  local l_seq=""

  if [[ -v "_ECHOC_CODES[$l_token]" ]]; then
    l_seq="${_ECHOC_CODES[$l_token]}"
  elif [[ "$l_token" =~ ^color([0-9]{1,3})(bg)?$ ]]; then
    local l_idx=$((10#${BASH_REMATCH[1]}))
    if ((l_idx >= 0 && l_idx <= 255)); then
      local l_layer=38
      [[ -n "${BASH_REMATCH[2]}" ]] && l_layer=48
      l_seq=$'\033'"[${l_layer};5;${l_idx}m"
    else
      _echoc_o_code=""
      return 1
    fi
  elif [[ "$l_token" =~ ^rgb\(([0-9]{1,3}),([0-9]{1,3}),([0-9]{1,3})\)(bg)?$ ]]; then
    local l_r=$((10#${BASH_REMATCH[1]}))
    local l_g=$((10#${BASH_REMATCH[2]}))
    local l_b=$((10#${BASH_REMATCH[3]}))
    if ((l_r <= 255 && l_g <= 255 && l_b <= 255)); then
      local l_layer=38
      [[ -n "${BASH_REMATCH[4]}" ]] && l_layer=48
      l_seq=$'\033'"[${l_layer};2;${l_r};${l_g};${l_b}m"
    else
      _echoc_o_code=""
      return 1
    fi
  elif [[ "$l_token" =~ ^#([0-9a-f]{3}|[0-9a-f]{6})(bg)?$ ]]; then
    local l_hex="${BASH_REMATCH[1]}"
    local l_layer=38
    [[ -n "${BASH_REMATCH[2]}" ]] && l_layer=48
    if ((${#l_hex} == 3)); then
      l_hex="${l_hex:0:1}${l_hex:0:1}${l_hex:1:1}${l_hex:1:1}${l_hex:2:1}${l_hex:2:1}"
    fi
    local l_r=$((16#${l_hex:0:2}))
    local l_g=$((16#${l_hex:2:2}))
    local l_b=$((16#${l_hex:4:2}))
    l_seq=$'\033'"[${l_layer};2;${l_r};${l_g};${l_b}m"
  else
    _echoc_o_code=""
    return 1
  fi

  if ((l_use_color)); then
    _echoc_o_code="$l_seq"
  else
    _echoc_o_code=""
  fi
  return 0
}

# @description Checks whether an argument is a `:tag:` formatting token. If matched, assigns
#   the lowercase inner tag name to the caller's nameref variable.
#
# @arg $1 string Name of the destination variable (passed by reference).
# @arg $2 string Argument string to inspect.
#
# @exitcode 0 Argument matched `:tag:` syntax; inner lowercase tag assigned to nameref.
# @exitcode 1 Argument is plain text; original argument assigned to nameref.
Echoc::private::is_command_code() {
  local -n _echoc_o_tag="$1"
  local l_arg="$2"

  if [[ "${l_arg,,}" =~ ^:([a-z0-9#(),]+):$ ]]; then
    _echoc_o_tag="${BASH_REMATCH[1]}"
    return 0
  fi

  _echoc_o_tag="$l_arg"
  return 1
}

# @description Builds a full-width `=` header banner string of length `$2` and assigns it to
#   the caller's nameref variable, caching the padding bar across calls.
#
# @arg $1 string Name of the destination variable (passed by reference).
# @arg $2 int Target terminal column width.
# @arg $3 string Optional header title text.
Echoc::private::format_header_line() {
  local -n _echoc_o_line="$1"
  local l_cols="$2"
  local l_title="$3"

  if ((${#_ECHOC_EQUALS_BAR} < l_cols)); then
    local l_pad=""
    printf -v l_pad '%*s' "$l_cols" ''
    _ECHOC_EQUALS_BAR="${l_pad// /=}"
  fi

  # Trim leading and trailing whitespace from title
  l_title="${l_title#"${l_title%%[![:space:]]*}"}"
  l_title="${l_title%"${l_title##*[![:space:]]}"}"

  local l_raw
  if [[ -n "$l_title" ]]; then
    l_raw="== $l_title $_ECHOC_EQUALS_BAR"
  else
    l_raw="$_ECHOC_EQUALS_BAR"
  fi

  _echoc_o_line="${l_raw:0:l_cols}"
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Prints the current terminal column width using `$COLUMNS` or `stty size < /dev/tty`,
#   falling back to the specified default if non-interactive or unavailable.
#
# @arg $1 int Optional fallback column width (default: 150).
#
# @stdout Terminal column count as an integer.
# @exitcode 0 Always succeeds.
Echoc::get_cols() {
  local l_default="${1:-150}"
  local l_cols="${COLUMNS:-}"

  if [[ -z "$l_cols" && -r /dev/tty ]]; then
    local l_tty_size=""
    l_tty_size=$({ stty size < /dev/tty; } 2> /dev/null || true)
    l_cols="${l_tty_size##* }"
  fi

  if [[ -z "$l_cols" || ! "$l_cols" =~ ^[0-9]+$ || "$l_cols" -le 0 ]]; then
    l_cols="$l_default"
  fi

  printf '%s\n' "$l_cols"
}

# @description Prints formatted and colorized text using inline `:tag:` tokens.
#   Supports foreground/background colors, text attributes, semantic aliases (`:header:`,
#   `:subheader:`, `:error:`, `:warning:`, `:info:`, `:debug:`), and full-width `:headerline:`
#   banners. Automatically appends a reset sequence and trailing newline unless suppressed.
#   Messages containing `:error:` or `:warning:` (`:warn:`) are written to stderr; all other
#   messages are written to stdout.
#
# @option -n | --skip-newline Do not print a trailing newline.
# @option --skip-reset Do not append an ANSI reset sequence at the end of output.
# @option -- Stop option parsing; treat all remaining arguments as message tokens.
#
# @arg $@ string Mix of `:tag:` formatting tokens and text segments to print.
#
# @stdout Formatted text when neither `:error:` nor `:warning:` (`:warn:`) is present.
# @stderr Formatted text when `:error:` or `:warning:` (`:warn:`) is present, or diagnostic error messages on invalid tag combinations.
#
# @exitcode 0 Message printed successfully.
# @exitcode 3 ($E_ECHOC_USAGE) Invalid token combination (e.g. combining `:headerline:` with other tags).
#
# @example
#   echoc :error: "Error:" :reset: " File not found"
#   echoc -n :green: "OK"
#   echoc :headerline: "Deployment Summary"
echoc() {
  local l_skip_newline=0
  local l_skip_reset=0
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- ${l_norm_args[@]+"${l_norm_args[@]}"}

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n | --skip-newline)
        l_skip_newline=1
        shift
        ;;
      --skip-reset)
        l_skip_reset=1
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- ${l_positional_args[@]+"${l_positional_args[@]}"}

  local l_is_stderr=0
  local l_arg="" l_tag=""
  for l_arg in "$@"; do
    if Echoc::private::is_command_code l_tag "$l_arg"; then
      if [[ "$l_tag" == "error" || "$l_tag" == "warning" || "$l_tag" == "warn" ]]; then
        l_is_stderr=1
        break
      fi
    fi
  done

  local l_target_fd=1
  ((l_is_stderr)) && l_target_fd=2

  local l_use_color=0
  Echoc::private::colors_enabled "$l_target_fd" && l_use_color=1

  local l_output=""
  local l_header_text=""
  local l_in_header=0
  local l_ansi_code=""

  for l_arg in "$@"; do
    if Echoc::private::is_command_code l_tag "$l_arg"; then
      if ((l_in_header)); then
        echo "Cannot send other color commands with a header line" >&2
        return "$E_ECHOC_USAGE"
      fi

      if [[ "$l_tag" == "headerline" || "$l_tag" == "headingline" ]]; then
        l_in_header=1
        continue
      fi

      if Echoc::private::get_ansi_code l_ansi_code "$l_tag" "$l_use_color"; then
        l_output+="$l_ansi_code"
      else
        l_output+="$l_arg"
      fi
    else
      if ((l_in_header)); then
        l_header_text+=" $l_arg"
      else
        l_output+="$l_arg"
      fi
    fi
  done

  if ((l_in_header)); then
    local l_cols=""
    l_cols=$(Echoc::get_cols 150)

    local l_banner="" l_header_color=""
    Echoc::private::format_header_line l_banner "$l_cols" "$l_header_text"
    Echoc::private::get_ansi_code l_header_color "header" "$l_use_color"
    l_output="${l_header_color}${l_banner}"
  fi

  if ((!l_skip_reset)); then
    Echoc::private::get_ansi_code l_ansi_code "reset" "$l_use_color"
    l_output+="$l_ansi_code"
  fi

  if ((l_is_stderr)); then
    if ((l_skip_newline)); then
      printf '%s' "$l_output" >&2
    else
      printf '%s\n' "$l_output" >&2
    fi
  else
    if ((l_skip_newline)); then
      printf '%s' "$l_output"
    else
      printf '%s\n' "$l_output"
    fi
  fi

  return 0
}
