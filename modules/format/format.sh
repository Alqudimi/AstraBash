#!/usr/bin/env bash
# =============================================================================
# AstraBash Module — format v1.0.0
# Data formatting utilities: bytes, durations, numbers, tables, CSV, JSON
# Pure-shell implementations — no external utilities required for core ops.
# =============================================================================

[[ -n "${_AB_MOD_FORMAT_LOADED:-}" ]] && return 0
readonly _AB_MOD_FORMAT_LOADED=1

# ---------------------------------------------------------------------------
# ab::format::bytes N [DECIMALS=1]
# Format a byte count as a human-readable string (1024-based).
# ---------------------------------------------------------------------------
ab::format::bytes() {
  local n="$1" d="${2:-1}"
  if ((n < 1024)); then
    printf '%dB' "${n}"
  elif ((n < 1048576)); then
    _ab_fmt_div "${n}" 1024 "${d}" "KB"
  elif ((n < 1073741824)); then
    _ab_fmt_div "${n}" 1048576 "${d}" "MB"
  elif ((n < 1099511627776)); then
    _ab_fmt_div "${n}" 1073741824 "${d}" "GB"
  else
    _ab_fmt_div "${n}" 1099511627776 "${d}" "TB"
  fi
}

_ab_fmt_div() {
  local num="$1" div="$2" decimals="$3" unit="$4"
  local int=$((num / div))
  local frac=$(((num % div) * (10 ** decimals) / div))
  if ((decimals == 0)); then
    printf '%d%s' "${int}" "${unit}"
  else
    printf '%d.%0*d%s' "${int}" "${decimals}" "${frac}" "${unit}"
  fi
}

# ---------------------------------------------------------------------------
# ab::format::duration_s SECONDS
# Format seconds as human-readable string (e.g. 3661 → "1h 1m 1s")
# ---------------------------------------------------------------------------
ab::format::duration_s() {
  local secs="${1:-0}" out=""
  local days=$((secs / 86400))
  local hours=$(((secs % 86400) / 3600))
  local mins=$(((secs % 3600) / 60))
  local s=$((secs % 60))
  if ((days > 0)); then out+="${days}d "; fi
  if ((hours > 0)); then out+="${hours}h "; fi
  if ((mins > 0)); then out+="${mins}m "; fi
  out+="${s}s"
  printf '%s' "${out}"
}

# ---------------------------------------------------------------------------
# ab::format::duration_ms MILLISECONDS
# Format milliseconds as human-readable string.
# ---------------------------------------------------------------------------
ab::format::duration_ms() {
  local ms="${1:-0}"
  if ((ms < 1000)); then
    printf '%dms' "${ms}"
  elif ((ms < 60000)); then
    printf '%d.%03ds' $((ms / 1000)) $((ms % 1000))
  else
    ab::format::duration_s $((ms / 1000))
  fi
}

# ---------------------------------------------------------------------------
# ab::format::number N [SEPARATOR=,]
# Format integer with thousands separators (e.g. 1234567 → "1,234,567")
# ---------------------------------------------------------------------------
ab::format::number() {
  local n="${1:-0}" sep="${2:-,}"
  local result="" i=0 len
  local str
  str="$(printf '%d' "${n}")"
  len="${#str}"
  local c
  for ((i = 0; i < len; i++)); do
    c="${str:$i:1}"
    if (((len - i) % 3 == 0 && i > 0)); then
      result+="${sep}"
    fi
    result+="${c}"
  done
  printf '%s' "${result}"
}

# ---------------------------------------------------------------------------
# ab::format::percent PART TOTAL [DECIMALS=1]
# Calculate and format a percentage.
# ---------------------------------------------------------------------------
ab::format::percent() {
  local part="${1:-0}" total="${2:-100}" decimals="${3:-1}"
  if ((total == 0)); then
    printf '0%%'
    return
  fi
  local int=$((part * 100 / total))
  local frac=$((((part * 100 % total) * (10 ** decimals)) / total))
  if ((decimals == 0)); then
    printf '%d%%' "${int}"
  else
    printf '%d.%0*d%%' "${int}" "${decimals}" "${frac}"
  fi
}

# ---------------------------------------------------------------------------
# ab::format::truncate STR MAXLEN [SUFFIX=…]
# Truncate a string to MAXLEN, appending SUFFIX if truncated.
# ---------------------------------------------------------------------------
ab::format::truncate() {
  local str="$1" maxlen="$2" suffix="${3:-…}"
  if ((maxlen == 0)); then
    printf ''
    return
  fi
  if ((${#str} <= maxlen)); then
    printf '%s' "${str}"
    return
  fi
  local trim=$((maxlen - ${#suffix}))
  if ((trim < 0)); then trim=0; fi
  printf '%s%s' "${str:0:${trim}}" "${suffix}"
}

# ---------------------------------------------------------------------------
# ab::format::pad_right STR WIDTH [CHAR= ]
# Pad a string on the right to WIDTH characters.
# ---------------------------------------------------------------------------
ab::format::pad_right() {
  local str="$1" width="$2" char="${3:- }"
  local pad=$((width - ${#str}))
  if ((pad <= 0)); then
    printf '%s' "${str}"
    return
  fi
  local padding
  padding="$(printf '%*s' "${pad}" '' | tr ' ' "${char:0:1}")"
  printf '%s%s' "${str}" "${padding}"
}

# ---------------------------------------------------------------------------
# ab::format::pad_left STR WIDTH [CHAR= ]
# Pad a string on the left to WIDTH characters.
# ---------------------------------------------------------------------------
ab::format::pad_left() {
  local str="$1" width="$2" char="${3:- }"
  local pad=$((width - ${#str}))
  if ((pad <= 0)); then
    printf '%s' "${str}"
    return
  fi
  local padding
  padding="$(printf '%*s' "${pad}" '' | tr ' ' "${char:0:1}")"
  printf '%s%s' "${padding}" "${str}"
}

# ---------------------------------------------------------------------------
# ab::format::center STR WIDTH [CHAR= ]
# Center a string within WIDTH characters.
# ---------------------------------------------------------------------------
ab::format::center() {
  local str="$1" width="$2" char="${3:- }"
  local total=$((width - ${#str}))
  if ((total <= 0)); then
    printf '%s' "${str}"
    return
  fi
  local lpad=$((total / 2))
  local rpad=$((total - lpad))
  local lp rp
  lp="$(printf '%*s' "${lpad}" '' | tr ' ' "${char:0:1}")"
  rp="$(printf '%*s' "${rpad}" '' | tr ' ' "${char:0:1}")"
  printf '%s%s%s' "${lp}" "${str}" "${rp}"
}

# ---------------------------------------------------------------------------
# ab::format::csv_row FIELD [FIELD ...]
# Format arguments as a CSV row (RFC 4180 quoting).
# ---------------------------------------------------------------------------
ab::format::csv_row() {
  local first=1 field
  for field in "$@"; do
    [[ "${first}" != "1" ]] && printf ','
    if [[ "${field}" == *[,\"$'\n'$'\r']* ]]; then
      field="${field//\"/\"\"}"
      printf '"%s"' "${field}"
    else
      printf '%s' "${field}"
    fi
    first=0
  done
  printf '\n'
}

# ---------------------------------------------------------------------------
# ab::format::tsv_row FIELD [FIELD ...]
# Format arguments as a TSV row (tabs replaced with spaces in values).
# ---------------------------------------------------------------------------
ab::format::tsv_row() {
  local first=1 field
  for field in "$@"; do
    [[ "${first}" != "1" ]] && printf '\t'
    printf '%s' "${field//$'\t'/ }"
    first=0
  done
  printf '\n'
}

# ---------------------------------------------------------------------------
# ab::format::json_str STR
# Escape STR for use as a JSON string value (with surrounding quotes).
# ---------------------------------------------------------------------------
ab::format::json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '"%s"' "${s}"
}

# ---------------------------------------------------------------------------
# ab::format::table HEADER_STR ROW [ROW ...]
# Render an ASCII box table. Fields separated by | within each argument.
# Header:  "Name|Version|Description"
# Row:     "str|2.0.0|String utilities"
# ---------------------------------------------------------------------------
ab::format::table() {
  local header_str="$1"
  shift

  local -a headers=()
  local -a rows=()
  local IFS='|'
  read -ra headers <<<"${header_str}"
  IFS=$'\n\t '

  local row
  for row in "$@"; do
    rows+=("${row}")
  done

  local ncols="${#headers[@]}"
  local -a widths=()
  local i
  for ((i = 0; i < ncols; i++)); do
    widths[$i]="${#headers[$i]}"
  done
  for row in "${rows[@]}"; do
    local -a fields=()
    IFS='|' read -ra fields <<<"${row}"
    IFS=$'\n\t '
    for ((i = 0; i < ${#fields[@]}; i++)); do
      if ((i >= ncols)); then
        widths[$i]=0
        ncols=$((i + 1))
      fi
      ((${#fields[$i]} > widths[$i])) && widths[$i]="${#fields[$i]}"
    done
  done

  # Build separator line
  local sep="+"
  for ((i = 0; i < ncols; i++)); do
    sep+="$(printf '%*s' $((widths[$i] + 2)) '' | tr ' ' '-')+"
  done

  printf '%s\n' "${sep}"
  printf '|'
  for ((i = 0; i < ncols; i++)); do
    printf ' %-*s |' "${widths[$i]}" "${headers[$i]:-}"
  done
  printf '\n%s\n' "${sep}"

  for row in "${rows[@]}"; do
    local -a fields=()
    IFS='|' read -ra fields <<<"${row}"
    IFS=$'\n\t '
    printf '|'
    for ((i = 0; i < ncols; i++)); do
      printf ' %-*s |' "${widths[$i]}" "${fields[$i]:-}"
    done
    printf '\n'
  done
  printf '%s\n' "${sep}"
}

# ---------------------------------------------------------------------------
# ab::format::banner TEXT [CHAR=#] [WIDTH=0 auto]
# Print a full-width banner line.
# ---------------------------------------------------------------------------
ab::format::banner() {
  local text="$1" char="${2:-#}" width="${3:-0}"
  local term_width
  if ((width == 0)); then
    term_width="$(tput cols 2>/dev/null || printf '80')"
    width="${term_width}"
  fi
  if [[ -z "${text}" ]]; then
    printf '%*s\n' "${width}" '' | tr ' ' "${char:0:1}"
    return
  fi
  local inner=" ${text} "
  local pad=$((width - ${#inner}))
  ((pad < 0)) && pad=0
  local lpad=$((pad / 2))
  local rpad=$((pad - lpad))
  local lp rp
  lp="$(printf '%*s' "${lpad}" '' | tr ' ' "${char:0:1}")"
  rp="$(printf '%*s' "${rpad}" '' | tr ' ' "${char:0:1}")"
  printf '%s%s%s\n' "${lp}" "${inner}" "${rp}"
}

# ---------------------------------------------------------------------------
# ab::format::hr [CHAR=-] [WIDTH=0 auto]
# Print a horizontal rule.
# ---------------------------------------------------------------------------
ab::format::hr() {
  local char="${1:--}" width="${2:-0}"
  if ((width == 0)); then
    width="$(tput cols 2>/dev/null || printf '80')"
  fi
  printf '%*s\n' "${width}" '' | tr ' ' "${char:0:1}"
}
