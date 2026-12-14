#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: fmt — Advanced Terminal Formatting Engine
# =============================================================================
# Zero-dependency formatting library. All layout computations use pure bash.
# Supports: tables, trees, boxes, columns, progress, diffs, code blocks.
# =============================================================================

[[ -n "${_AB_MOD_FMT_LOADED:-}" ]] && return 0
readonly _AB_MOD_FMT_LOADED=1

# ---------------------------------------------------------------------------
# ANSI constants (local to this module — no external dep)
# ---------------------------------------------------------------------------
_FMT_RESET="\033[0m"
_FMT_BOLD="\033[1m"
_FMT_DIM="\033[2m"
_FMT_CYAN="\033[1;36m"
_FMT_YELLOW="\033[1;33m"
_FMT_GREEN="\033[0;32m"
_FMT_RED="\033[0;31m"
_FMT_GRAY="\033[0;90m"
_FMT_WHITE="\033[0;37m"

# ---------------------------------------------------------------------------
# ab::fmt::terminal_width — get terminal width (fallback to 80)
# ---------------------------------------------------------------------------
ab::fmt::terminal_width() {
  local w
  w="$(tput cols 2>/dev/null)" || w="${COLUMNS:-80}"
  printf '%d' "${w:-80}"
}

# ---------------------------------------------------------------------------
# ab::fmt::strip_ansi STR — remove ANSI escape sequences
# ---------------------------------------------------------------------------
ab::fmt::strip_ansi() {
  local str="$1"
  local stripped
  stripped="$(printf '%s' "${str}" | sed $'s/\033\[[0-9;]*[mKHFABCDGJsuhl]//g' 2>/dev/null)"
  [[ $? -eq 0 ]] && {
    printf '%s' "${stripped}"
    return 0
  }
  printf '%s' "${str}"
}

# ---------------------------------------------------------------------------
# ab::fmt::visible_len STR — string length ignoring ANSI codes
# ---------------------------------------------------------------------------
ab::fmt::visible_len() {
  local stripped
  stripped="$(ab::fmt::strip_ansi "$1")"
  printf '%d' "${#stripped}"
}

# ---------------------------------------------------------------------------
# ab::fmt::align_left STR WIDTH [PAD_CHAR]
# ---------------------------------------------------------------------------
ab::fmt::align_left() {
  local str="$1" width="${2:-0}" pad="${3:- }"
  local vlen
  vlen="$(ab::fmt::visible_len "${str}")"
  local pad_len=$((width - vlen))
  local padding=""
  local i
  for ((i = 0; i < pad_len; i++)); do padding+="${pad:0:1}"; done
  printf '%s%s' "${str}" "${padding}"
}

# ---------------------------------------------------------------------------
# ab::fmt::align_right STR WIDTH [PAD_CHAR]
# ---------------------------------------------------------------------------
ab::fmt::align_right() {
  local str="$1" width="${2:-0}" pad="${3:- }"
  local vlen
  vlen="$(ab::fmt::visible_len "${str}")"
  local pad_len=$((width - vlen))
  local padding=""
  local i
  for ((i = 0; i < pad_len; i++)); do padding+="${pad:0:1}"; done
  printf '%s%s' "${padding}" "${str}"
}

# ---------------------------------------------------------------------------
# ab::fmt::align_center STR WIDTH [PAD_CHAR]
# ---------------------------------------------------------------------------
ab::fmt::align_center() {
  local str="$1" width="${2:-0}" pad="${3:- }"
  local vlen
  vlen="$(ab::fmt::visible_len "${str}")"
  local pad_total=$((width - vlen))
  # Bias extra padding to the left so "  hello " not " hello  " for odd totals
  local pad_left=$(((pad_total + 1) / 2))
  local pad_right=$((pad_total - pad_left))
  local lpad="" rpad="" i
  for ((i = 0; i < pad_left; i++)); do lpad+="${pad:0:1}"; done
  for ((i = 0; i < pad_right; i++)); do rpad+="${pad:0:1}"; done
  printf '%s%s%s' "${lpad}" "${str}" "${rpad}"
}

# ---------------------------------------------------------------------------
# ab::fmt::wrap TEXT [WIDTH] — word-wrap text to width
# ---------------------------------------------------------------------------
ab::fmt::wrap() {
  local text="$1" width="${2:-$(ab::fmt::terminal_width)}"
  local line="" word result=""
  for word in ${text}; do
    if ((${#line} + ${#word} + 1 > width)); then
      result+="${line}"$'\n'
      line="${word}"
    elif [[ -z "${line}" ]]; then
      line="${word}"
    else
      line+=" ${word}"
    fi
  done
  [[ -n "${line}" ]] && result+="${line}"
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::fmt::ruler [WIDTH] [CHAR] — horizontal rule line
# ---------------------------------------------------------------------------
ab::fmt::ruler() {
  local width="${1:-$(ab::fmt::terminal_width)}" char="${2:-─}"
  local line="" i
  for ((i = 0; i < width; i++)); do line+="${char}"; done
  printf '%b%s%b\n' "${_FMT_GRAY}" "${line}" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::section TITLE — section header with ruler
# ---------------------------------------------------------------------------
ab::fmt::section() {
  local title="$1"
  local width
  width="$(ab::fmt::terminal_width)"
  printf '\n%b%s%b\n' "${_FMT_CYAN}${_FMT_BOLD}" "${title}" "${_FMT_RESET}"
  ab::fmt::ruler "${width}"
}

# ---------------------------------------------------------------------------
# ab::fmt::box TITLE [LINES...] — single-line box around content
# Usage: ab::fmt::box "Title" "line1" "line2" ...
# ---------------------------------------------------------------------------
ab::fmt::box() {
  local title="$1"
  shift
  local lines=("$@")
  local max_len="${#title}"
  local line
  for line in "${lines[@]}"; do
    local vlen
    vlen="$(ab::fmt::visible_len "${line}")"
    if ((vlen > max_len)); then
      max_len="${vlen}"
    fi
  done
  local inner_width=$((max_len + 2))
  # SC2155 hygiene (2.3.13): declare first, assign second — printf/seq here
  # are deterministic (integer width), but masking their rc behind `local`
  # would hide any future regression in this path.
  local top_border bot_border
  top_border="╭$(printf '%.0s─' $(seq 1 $inner_width))╮"
  bot_border="╰$(printf '%.0s─' $(seq 1 $inner_width))╯"

  printf '%b%s%b\n' "${_FMT_CYAN}" "${top_border}" "${_FMT_RESET}"
  if [[ -n "${title}" ]]; then
    local title_padded
    title_padded="$(ab::fmt::align_center "${title}" "${inner_width}")"
    printf '%b│%b%s%b│%b\n' "${_FMT_CYAN}" "${_FMT_BOLD}" "${title_padded}" "${_FMT_RESET}${_FMT_CYAN}" "${_FMT_RESET}"
    printf '%b├%s┤%b\n' "${_FMT_CYAN}" "$(printf '%.0s─' $(seq 1 $inner_width))" "${_FMT_RESET}"
  fi
  for line in "${lines[@]}"; do
    local padded
    padded="$(ab::fmt::align_left " ${line}" $((inner_width)))"
    printf '%b│%b%s%b│%b\n' "${_FMT_CYAN}" "${_FMT_RESET}" "${padded}" "${_FMT_CYAN}" "${_FMT_RESET}"
  done
  printf '%b%s%b\n' "${_FMT_CYAN}" "${bot_border}" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::box_double TITLE [LINES...] — double-line box
# ---------------------------------------------------------------------------
ab::fmt::box_double() {
  local title="$1"
  shift
  local lines=("$@")
  local max_len="${#title}"
  local line
  for line in "${lines[@]}"; do
    local vlen
    vlen="$(ab::fmt::visible_len "${line}")"
    if ((vlen > max_len)); then
      max_len="${vlen}"
    fi
  done
  local inner_width=$((max_len + 2))
  printf '%b╔%s╗%b\n' "${_FMT_CYAN}" "$(printf '%.0s═' $(seq 1 $inner_width))" "${_FMT_RESET}"
  if [[ -n "${title}" ]]; then
    local title_padded
    title_padded="$(ab::fmt::align_center "${title}" "${inner_width}")"
    printf '%b║%b%s%b║%b\n' "${_FMT_CYAN}" "${_FMT_BOLD}" "${title_padded}" "${_FMT_RESET}${_FMT_CYAN}" "${_FMT_RESET}"
    printf '%b╠%s╣%b\n' "${_FMT_CYAN}" "$(printf '%.0s═' $(seq 1 $inner_width))" "${_FMT_RESET}"
  fi
  for line in "${lines[@]}"; do
    local padded
    padded="$(ab::fmt::align_left " ${line}" "${inner_width}")"
    printf '%b║%b%s%b║%b\n' "${_FMT_CYAN}" "${_FMT_RESET}" "${padded}" "${_FMT_CYAN}" "${_FMT_RESET}"
  done
  printf '%b╚%s╝%b\n' "${_FMT_CYAN}" "$(printf '%.0s═' $(seq 1 $inner_width))" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::kv KEY VALUE [COLOR] — key: value output
# ---------------------------------------------------------------------------
ab::fmt::kv() {
  local key="$1" value="$2" key_color="${3:-${_FMT_YELLOW}}"
  printf '%b%-20s%b%s\n' "${key_color}" "${key}:" "${_FMT_RESET}" "${value}"
}

# ---------------------------------------------------------------------------
# ab::fmt::kv_table — print associative array as key-value table
# Usage: ab::fmt::kv_table KEY1 VAL1 KEY2 VAL2 ...
# ---------------------------------------------------------------------------
ab::fmt::kv_table() {
  local max_key=0
  local -a pairs=("$@")
  local i
  for ((i = 0; i < ${#pairs[@]}; i += 2)); do
    if ((${#pairs[$i]} > max_key)); then
      max_key="${#pairs[$i]}"
    fi
  done
  for ((i = 0; i < ${#pairs[@]}; i += 2)); do
    local k="${pairs[$i]}" v="${pairs[$((i + 1))]:-}"
    printf '%b%-*s%b  %s\n' "${_FMT_YELLOW}" "$((max_key + 1))" "${k}:" "${_FMT_RESET}" "${v}"
  done
}

# ---------------------------------------------------------------------------
# ab::fmt::table HEADERS... -- ROW1_COL1 ROW1_COL2 ... -- ROW2...
# Simple table renderer. Separator between header and rows is "--"
# Usage:
#   ab::fmt::table "Name" "Age" "City" -- "Alice" "30" "NYC" -- "Bob" "25" "LA"
# ---------------------------------------------------------------------------
ab::fmt::table() {
  local -a headers=()
  local -a rows=()
  local in_header=1

  local arg
  for arg in "$@"; do
    if [[ "${arg}" == "--" ]]; then
      in_header=0
      continue
    fi
    if [[ "${in_header}" == "1" ]]; then
      headers+=("${arg}")
    else
      rows+=("${arg}")
    fi
  done

  local ncols="${#headers[@]}"
  if ((ncols == 0)); then
    return 1
  fi

  # Calculate column widths
  local -a col_widths=()
  local i
  for ((i = 0; i < ncols; i++)); do
    col_widths[$i]="${#headers[$i]}"
  done

  local j
  for ((j = 0; j < ${#rows[@]}; j++)); do
    local col_idx=$((j % ncols))
    local cell_len="${#rows[$j]}"
    if ((cell_len > col_widths[$col_idx])); then
      col_widths[$col_idx]="${cell_len}"
    fi
  done

  # Build separator
  local sep="┼"
  for ((i = 0; i < ncols; i++)); do
    local w=$((col_widths[$i] + 2))
    local dashes=""
    local d
    for ((d = 0; d < w; d++)); do dashes+="─"; done
    sep+="${dashes}┼"
  done

  local top_sep="┌"
  local mid_sep="├"
  local bot_sep="└"
  for ((i = 0; i < ncols; i++)); do
    local w=$((col_widths[$i] + 2))
    local ds=""
    local d
    for ((d = 0; d < w; d++)); do ds+="─"; done
    if ((i < ncols - 1)); then
      top_sep+="${ds}┬"
      mid_sep+="${ds}┼"
      bot_sep+="${ds}┴"
    else
      top_sep+="${ds}┐"
      mid_sep+="${ds}┤"
      bot_sep+="${ds}┘"
    fi
  done

  # Print top border
  printf '%b%s%b\n' "${_FMT_GRAY}" "${top_sep}" "${_FMT_RESET}"

  # Print header row
  printf '%b│%b' "${_FMT_GRAY}" "${_FMT_RESET}"
  for ((i = 0; i < ncols; i++)); do
    local cell
    cell="$(ab::fmt::align_left " ${headers[$i]}" $((col_widths[$i] + 2)))"
    printf '%b%s%b%b│%b' "${_FMT_BOLD}" "${cell}" "${_FMT_RESET}" "${_FMT_GRAY}" "${_FMT_RESET}"
  done
  printf '\n'

  # Mid border (header/data separator)
  printf '%b%s%b\n' "${_FMT_GRAY}" "${mid_sep}" "${_FMT_RESET}"

  # Print data rows
  local row_count=$((${#rows[@]} / ncols))
  local r
  for ((r = 0; r < row_count; r++)); do
    printf '%b│%b' "${_FMT_GRAY}" "${_FMT_RESET}"
    for ((i = 0; i < ncols; i++)); do
      local cell_val="${rows[$((r * ncols + i))]:-}"
      local cell
      cell="$(ab::fmt::align_left " ${cell_val}" $((col_widths[$i] + 2)))"
      printf '%s%b│%b' "${cell}" "${_FMT_GRAY}" "${_FMT_RESET}"
    done
    printf '\n'
  done

  # Bottom border
  printf '%b%s%b\n' "${_FMT_GRAY}" "${bot_sep}" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::table_simple — simple text table without borders
# Usage: ab::fmt::table_simple "Name" "Age" -- "Alice" "30" -- "Bob" "25"
# ---------------------------------------------------------------------------
ab::fmt::table_simple() {
  local -a headers=()
  local -a rows=()
  local in_header=1

  local arg
  for arg in "$@"; do
    if [[ "${arg}" == "--" ]]; then
      in_header=0
      continue
    fi
    [[ "${in_header}" == "1" ]] && headers+=("${arg}") || rows+=("${arg}")
  done

  local ncols="${#headers[@]}"
  if ((ncols == 0)); then
    return 1
  fi

  local -a col_widths=()
  local i
  for ((i = 0; i < ncols; i++)); do col_widths[$i]="${#headers[$i]}"; done

  local j
  for ((j = 0; j < ${#rows[@]}; j++)); do
    local col_idx=$((j % ncols))
    if ((${#rows[$j]} > col_widths[$col_idx])); then
      col_widths[$col_idx]="${#rows[$j]}"
    fi
  done

  # Header
  for ((i = 0; i < ncols; i++)); do
    printf '%b%-*s%b' "${_FMT_BOLD}" "$((col_widths[$i] + 2))" "${headers[$i]}" "${_FMT_RESET}"
  done
  printf '\n'

  # Separator
  for ((i = 0; i < ncols; i++)); do
    local ds=""
    local d
    for ((d = 0; d < col_widths[$i] + 2; d++)); do ds+="─"; done
    printf '%b%s%b' "${_FMT_GRAY}" "${ds}" "${_FMT_RESET}"
  done
  printf '\n'

  # Rows
  local row_count=$((${#rows[@]} / ncols))
  local r
  for ((r = 0; r < row_count; r++)); do
    for ((i = 0; i < ncols; i++)); do
      local cell_val="${rows[$((r * ncols + i))]:-}"
      printf '%-*s' "$((col_widths[$i] + 2))" "${cell_val}"
    done
    printf '\n'
  done
}

# ---------------------------------------------------------------------------
# ab::fmt::columns ITEMS... — arrange items in N columns
# Usage: ab::fmt::columns [--cols N] item1 item2 ...
# ---------------------------------------------------------------------------
ab::fmt::columns() {
  local ncols=3
  local -a items=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --cols)
        ncols="$2"
        shift 2
        ;;
      *)
        items+=("$1")
        shift
        ;;
    esac
  done

  [[ ${#items[@]} -eq 0 ]] && return 0

  local col_width=$((($(ab::fmt::terminal_width) - 4) / ncols))
  local i
  for ((i = 0; i < ${#items[@]}; i++)); do
    local cell
    cell="$(ab::fmt::align_left "${items[$i]}" "${col_width}")"
    printf '%s' "${cell}"
    if (((i + 1) % ncols == 0)); then
      printf '\n'
    fi
  done
  if ((${#items[@]} % ncols != 0)); then
    printf '\n'
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::tree ROOT [CHILDREN_FUNC] — render tree structure
# Simple usage: pipe node data with indentation
# ---------------------------------------------------------------------------
ab::fmt::tree() {
  local root="${1:-tree}"
  printf '%b%s%b\n' "${_FMT_CYAN}${_FMT_BOLD}" "${root}" "${_FMT_RESET}"
}

ab::fmt::tree_node() {
  local name="$1" depth="${2:-0}" is_last="${3:-0}"
  local prefix=""
  local i
  for ((i = 0; i < depth; i++)); do prefix+="│   "; done

  if [[ "${is_last}" == "1" ]]; then
    printf '%b%s└── %b%s%b\n' "${_FMT_GRAY}" "${prefix}" "${_FMT_RESET}" "${name}" "${_FMT_RESET}"
  else
    printf '%b%s├── %b%s%b\n' "${_FMT_GRAY}" "${prefix}" "${_FMT_RESET}" "${name}" "${_FMT_RESET}"
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::badge LABEL [COLOR] — small inline badge
# ---------------------------------------------------------------------------
ab::fmt::badge() {
  local label="$1" color="${2:-${_FMT_CYAN}}"
  printf '%b %s %b' "${color}" "${label}" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::progress CURRENT TOTAL [WIDTH] — ASCII progress fraction
# ---------------------------------------------------------------------------
ab::fmt::progress() {
  local current="$1" total="$2" width="${3:-40}"
  if ((total == 0)); then
    printf '[%-*s] 0%%' "${width}" ""
    return
  fi
  local filled=$((current * width / total))
  local bar=""
  local i
  for ((i = 0; i < filled; i++)); do bar+="█"; done
  for ((i = filled; i < width; i++)); do bar+="░"; done
  local pct=$((current * 100 / total))
  printf '%b[%s]%b %d%%' "${_FMT_GREEN}" "${bar}" "${_FMT_RESET}" "${pct}"
}

# ---------------------------------------------------------------------------
# ab::fmt::progress_bar CURRENT TOTAL [LABEL] — full progress bar line
# ---------------------------------------------------------------------------
ab::fmt::progress_bar() {
  local current="$1" total="$2" label="${3:-Progress}"
  local width=30
  local bar_str
  bar_str="$(ab::fmt::progress "${current}" "${total}" "${width}")"
  printf '%b%-15s%b %s %b%d/%d%b\n' \
    "${_FMT_YELLOW}" "${label}" "${_FMT_RESET}" \
    "${bar_str}" \
    "${_FMT_GRAY}" "${current}" "${total}" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::list ITEMS... — unordered list
# ---------------------------------------------------------------------------
ab::fmt::list() {
  local item
  for item in "$@"; do
    printf '  %b•%b %s\n' "${_FMT_CYAN}" "${_FMT_RESET}" "${item}"
  done
}

# ---------------------------------------------------------------------------
# ab::fmt::ordered_list ITEMS... — numbered list
# ---------------------------------------------------------------------------
ab::fmt::ordered_list() {
  local n=1 item
  for item in "$@"; do
    printf '  %b%d.%b %s\n' "${_FMT_CYAN}" "${n}" "${_FMT_RESET}" "${item}"
    n=$((n + 1))
  done
}

# ---------------------------------------------------------------------------
# ab::fmt::code TEXT [LANG] — code block display
# ---------------------------------------------------------------------------
ab::fmt::code() {
  local text="$1" lang="${2:-}"
  local width
  width="$(ab::fmt::terminal_width)"
  local label="${lang:+ ${lang}}"
  printf '%b┌─%s%s─┐%b\n' "${_FMT_GRAY}" "code${label}" "$(printf '%.0s─' $(seq 1 $((width - 8 - ${#lang}))))" "${_FMT_RESET}"
  local line
  while IFS= read -r line; do
    printf '%b│%b %s\n' "${_FMT_GRAY}" "${_FMT_RESET}" "${line}"
  done <<<"${text}"
  printf '%b└%s┘%b\n' "${_FMT_GRAY}" "$(printf '%.0s─' $(seq 1 $((width - 2))))" "${_FMT_RESET}"
}

# ---------------------------------------------------------------------------
# ab::fmt::diff OLD NEW — side-by-side diff display
# ---------------------------------------------------------------------------
ab::fmt::diff() {
  local old_text="$1" new_text="$2"
  local width
  width="$(ab::fmt::terminal_width)"
  local half=$(((width - 3) / 2))

  printf '%b%-*s │ %-*s%b\n' "${_FMT_BOLD}" "${half}" "OLD" "${half}" "NEW" "${_FMT_RESET}"
  ab::fmt::ruler "${width}"

  local -a old_lines new_lines
  local IFS_SAVE="${IFS}"
  IFS=$'\n'
  read -ra old_lines <<<"${old_text}"
  read -ra new_lines <<<"${new_text}"
  IFS="${IFS_SAVE}"

  local max_lines="${#old_lines[@]}"
  if ((${#new_lines[@]} > max_lines)); then
    max_lines="${#new_lines[@]}"
  fi

  local i
  for ((i = 0; i < max_lines; i++)); do
    local old_line="${old_lines[$i]:-}"
    local new_line="${new_lines[$i]:-}"

    local old_color="${_FMT_RESET}"
    local new_color="${_FMT_RESET}"
    [[ "${old_line}" != "${new_line}" ]] && old_color="${_FMT_RED}" && new_color="${_FMT_GREEN}"

    local old_truncated="${old_line:0:${half}}"
    local new_truncated="${new_line:0:${half}}"
    printf '%b%-*s%b %b│%b %b%-*s%b\n' \
      "${old_color}" "${half}" "${old_truncated}" "${_FMT_RESET}" \
      "${_FMT_GRAY}" "${_FMT_RESET}" \
      "${new_color}" "${half}" "${new_truncated}" "${_FMT_RESET}"
  done
}

# ---------------------------------------------------------------------------
# ab::fmt::number N [DECIMALS] — format number with thousands separator
# ---------------------------------------------------------------------------
ab::fmt::number() {
  local n="$1" decimals="${2:-0}"
  if command -v awk &>/dev/null; then
    if ((decimals > 0)); then
      printf "%.${decimals}f" "${n}" | awk '{
        n=split($0, a, ".")
        s=a[1]; frac=(n>1) ? "."a[2] : ""
        while(length(s)>3) {
          s=substr(s,1,length(s)-3)","substr(s,length(s)-2)
        }
        printf "%s%s\n", s, frac
      }'
    else
      printf '%d' "${n}" | awk '{
        s=$0; r=""
        while(length(s)>3) {
          r=","substr(s,length(s)-2) r
          s=substr(s,1,length(s)-3)
        }
        print s r
      }'
    fi
  else
    printf '%s' "${n}"
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::bytes BYTES — human-readable byte size
# ---------------------------------------------------------------------------
ab::fmt::bytes() {
  local bytes="$1"
  if ((bytes < 1024)); then
    printf '%d B' "${bytes}"
  elif ((bytes < 1048576)); then
    printf '%.1f KB' "$(echo "scale=1; ${bytes}/1024" | bc 2>/dev/null || printf '%d' $((bytes / 1024)))"
  elif ((bytes < 1073741824)); then
    printf '%.1f MB' "$(echo "scale=1; ${bytes}/1048576" | bc 2>/dev/null || printf '%d' $((bytes / 1048576)))"
  else
    printf '%.1f GB' "$(echo "scale=1; ${bytes}/1073741824" | bc 2>/dev/null || printf '%d' $((bytes / 1073741824)))"
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::duration SECONDS — human-readable duration
# ---------------------------------------------------------------------------
ab::fmt::duration() {
  local secs="$1"
  if ((secs < 60)); then
    printf '%ds' "${secs}"
  elif ((secs < 3600)); then
    printf '%dm%ds' $((secs / 60)) $((secs % 60))
  elif ((secs < 86400)); then
    printf '%dh%dm' $((secs / 3600)) $(((secs % 3600) / 60))
  else
    printf '%dd%dh' $((secs / 86400)) $(((secs % 86400) / 3600))
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::percent NUMERATOR DENOMINATOR [DECIMALS]
# ---------------------------------------------------------------------------
ab::fmt::percent() {
  local num="$1" den="$2" dec="${3:-1}"
  if ((den == 0)); then
    printf '0%%'
    return
  fi
  if command -v awk &>/dev/null; then
    awk "BEGIN { printf \"%.${dec}f%%\n\", (${num}/${den})*100 }"
  else
    printf '%d%%' $((num * 100 / den))
  fi
}

# ---------------------------------------------------------------------------
# ab::fmt::json_pretty JSON — pretty-print JSON if jq available
# ---------------------------------------------------------------------------
ab::fmt::json_pretty() {
  local json="$1"
  if command -v jq &>/dev/null; then
    printf '%s' "${json}" | jq . 2>/dev/null || printf '%s\n' "${json}"
  else
    printf '%s\n' "${json}"
  fi
}
