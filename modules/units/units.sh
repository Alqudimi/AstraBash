#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: units — Human-Friendly Unit Conversions
# =============================================================================
# Pure-shell unit conversion helpers — NO external tools (no awk, no bc, no
# python). All arithmetic is bash 64-bit integer math on scaled values:
#
#   Decimal fractions are carried as MILLI-units (value x 1000) internally,
#   so "37.5" is handled as 37500 throughout. Results are rounded half away
#   from zero, then trailing zeros are trimmed on output.
#
# Covered domains:
#   Bytes      — parse/format human sizes, convert between B/KB/MB/GB/TB
#                (SI, 1000-based) and KiB/MiB/GiB/TiB (IEC, 1024-based)
#   Durations  — seconds <-> "1h 2m 3s" compact human strings
#   Temperature— convert between Celsius, Fahrenheit and Kelvin
#
# Numeric contract:
#   - Every numeric argument is validated BEFORE any arithmetic: non-conforming
#     input gets "[units] WARN: ..." on stderr + rc=1 (never a silent 0, never
#     a "bad substitution" abort under set -e).
#   - All values stay inside bash's signed 64-bit range; conversions that
#     would overflow fail cleanly with an out-of-range warning.
#   - Bash treats literals with leading zeros as octal inside (( )) — every
#     user-supplied number is forced decimal with the 10# prefix.
#
# Error convention (matches arr/schema/queue house style):
#   rejection = loud one-line WARN on stderr + return 1
# =============================================================================

[[ -n "${_AB_MOD_UNITS_LOADED:-}" ]] && return 0
readonly _AB_MOD_UNITS_LOADED=1

# Max signed 64-bit integer — bash arithmetic's hard ceiling.
_AB_UNITS_MAX=9223372036854775807

# ---------------------------------------------------------------------------
# Internal: string-safe 64-bit range check.
# Bash (( )) WRAPS values beyond 2^63-1 — the wrapped result can be negative
# OR a positive garbage number that sails past every arithmetic check, so
# the magnitude must be validated as a STRING before any arithmetic eval.
# Leading zeros are stripped first ("0009" == "9"). Returns 0 when STR is
# a valid integer <= MAXVAL; warns + returns 1 otherwise.
# ---------------------------------------------------------------------------
_ab_units::check_range() {
  local v="$1" max_val="$2" what="$3"
  local t="${v}"
  t="${t#"${t%%[!0]*}"}"   # strip ALL leading zeros; empty means value 0
  if [[ -z "${t}" ]]; then
    return 0
  fi
  local max_str="${max_val}"
  if (( ${#t} > ${#max_str} )) ||
     { (( ${#t} == ${#max_str} )) && [[ "${t}" > "${max_str}" ]]; }; then
    printf '[units] WARN: %s out of 64-bit range: %s\n' "${what}" "${v}" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------
# Internal: strict NON-NEGATIVE integer gate (bytes, seconds).
# Prints the forced-decimal value on success so callers never re-evaluate
# an unvalidated literal.
# ---------------------------------------------------------------------------
_ab_units::gate_uint() {
  local v="$1" what="$2"
  if [[ ! "${v}" =~ ^[0-9]+$ ]]; then
    printf '[units] WARN: %s must be a non-negative integer, got: %s\n' "${what}" "${v}" >&2
    return 1
  fi
  _ab_units::check_range "${v}" "${_AB_UNITS_MAX}" "${what}" || return 1
  printf '%s' "$((10#${v}))"
}

# ---------------------------------------------------------------------------
# Internal: decimal string -> MILLI integer (value x 1000).
# Accepts an optional sign, digits, and a fraction of ANY length — digits
# beyond the third are truncated (37.5555 -> 37555, documented behavior).
# Rejects anything that is not a plain decimal number.
# ---------------------------------------------------------------------------
_ab_units::parse_scaled() {
  local v="$1" what="$2"
  if [[ ! "${v}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
    printf '[units] WARN: %s must be a decimal number, got: %s\n' "${what}" "${v}" >&2
    return 1
  fi
  local sign="" body="${v}" int_str frac_str milli
  [[ "${body}" == -* ]] && { sign="-"; body="${body#-}"; }
  if [[ "${body}" == *.* ]]; then
    int_str="${body%%.*}"
    frac_str="${body#*.}"
  else
    int_str="${body}"
    frac_str="0"
  fi
  # Integer part must fit the milli domain (int x 1000 <= MAX). Validated as
  # a STRING first — (( )) wraps out-of-range values into silent garbage.
  local milli_cap=$(( _AB_UNITS_MAX / 1000 ))
  _ab_units::check_range "${int_str}" "${milli_cap}" "${what}" || return 1
  local int_val=$((10#${int_str}))
  milli=$(( int_val * 1000 ))
  # Fraction: keep at most 3 digits, right-pad short ones ("5" -> "500").
  frac_str="${frac_str}000"
  milli=$(( milli + 10#${frac_str:0:3} ))
  if [[ "${sign}" == "-" ]] && (( milli != 0 )); then
    milli=$((-milli))
  fi
  printf '%s' "${milli}"
}

# ---------------------------------------------------------------------------
# Internal: round-half-away-from-zero integer division. DEN must be > 0.
# ---------------------------------------------------------------------------
_ab_units::div_round() {
  local n="$1" d="$2" sign="" q r
  if (( n < 0 )); then
    sign="-"
    n=$((-n))
  fi
  q=$((n / d))
  r=$((n % d))
  (( 2 * r >= d )) && q=$((q + 1))
  printf '%s%s' "${sign}" "${q}"
}

# ---------------------------------------------------------------------------
# Internal: MILLI integer -> decimal string, trailing zeros trimmed.
#   1500 -> "1.5"   2000 -> "2"   -500 -> "-0.5"   927 -> "0.927"
# ---------------------------------------------------------------------------
_ab_units::fmt_milli() {
  local m="$1" sign="" ip fp
  if (( m < 0 )); then
    sign="-"
    m=$((-m))
  fi
  ip=$((m / 1000))
  fp=$((m % 1000))
  if (( fp == 0 )); then
    printf '%s%s' "${sign}" "${ip}"
  else
    local fs
    fs="$(printf '%03d' "${fp}")"
    # strip ALL trailing zeros ("500"->"5", "020"->"02", "000" handled above)
    fs="${fs%"${fs##*[!0]}"}"
    printf '%s%s.%s' "${sign}" "${ip}" "${fs}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: HUNDREDTHS integer -> display string, trailing zeros trimmed.
# Used by to_human for compact 2-decimal display.
#   150 -> "1.5"   100 -> "1"   5 -> "0.05"
# ---------------------------------------------------------------------------
_ab_units::fmt_hundredths() {
  local d2="$1" ip fp fs
  ip=$((d2 / 100))
  fp=$((d2 % 100))
  if (( fp == 0 )); then
    printf '%s' "${ip}"
  else
    fs="$(printf '%02d' "${fp}")"
    fs="${fs%"${fs##*[!0]}"}"
    printf '%s.%s' "${ip}" "${fs}"
  fi
}

# ---------------------------------------------------------------------------
# Internal: byte-unit table. Maps a lowercased unit token to its byte factor.
# Sets _AB_UNITS_FACTOR; returns 1 for unknown units (with a WARN that lists
# every accepted spelling so the user never has to guess).
# ---------------------------------------------------------------------------
_ab_units::byte_factor() {
  case "$1" in
    b)   _AB_UNITS_FACTOR=1 ;;
    kb)  _AB_UNITS_FACTOR=1000 ;;
    mb)  _AB_UNITS_FACTOR=1000000 ;;
    gb)  _AB_UNITS_FACTOR=1000000000 ;;
    tb)  _AB_UNITS_FACTOR=1000000000000 ;;
    kib) _AB_UNITS_FACTOR=1024 ;;
    mib) _AB_UNITS_FACTOR=1048576 ;;
    gib) _AB_UNITS_FACTOR=1073741824 ;;
    tib) _AB_UNITS_FACTOR=1099511627776 ;;
    *)
      printf '[units] WARN: unknown byte unit: %s (valid: B KB MB GB TB KiB MiB GiB TiB)\n' "$1" >&2
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Internal: staged milli x factor / 1000 -> whole bytes, overflow-safe.
# Splits the multiplication so no intermediate value can exceed the 64-bit
# ceiling: base = (milli/1000)*factor is range-gated first, then the
# fractional remainder contributes at most factor bytes.
# Sets _AB_UNITS_BYTES; returns 1 with an out-of-range WARN on overflow.
# ---------------------------------------------------------------------------
_ab_units::milli_to_bytes() {
  local milli="$1" factor="$2" q_m base add
  q_m=$((milli / 1000))
  if (( q_m > _AB_UNITS_MAX / factor )); then
    printf '[units] WARN: value out of 64-bit range\n' >&2
    return 1
  fi
  base=$((q_m * factor))
  add=$(( (milli % 1000) * factor ))
  add=$(_ab_units::div_round "${add}" 1000)
  if (( base > _AB_UNITS_MAX - add )); then
    printf '[units] WARN: value out of 64-bit range\n' >&2
    return 1
  fi
  _AB_UNITS_BYTES=$((base + add))
}

# ---------------------------------------------------------------------------
# ab::units::to_human BYTES [FORMAT]
# Format a byte count as a compact human string, auto-picking the largest
# unit the value reaches. FORMAT selects the scale family:
#   iec (default) — 1024-based, KiB / MiB / GiB / TiB
#   si            — 1000-based,  KB / MB / GB / TB
# Output uses at most 2 decimals (half-up rounding), trailing zeros trimmed.
# Values below the first unit are printed as plain bytes.
#   0 -> "0 B"   999 -> "999 B"   1536 -> "1.5 KiB"   1048576 -> "1 MiB"
# ---------------------------------------------------------------------------
ab::units::to_human() {
  local bytes fmt
  bytes="$(_ab_units::gate_uint "${1:-}" "bytes")" || return 1
  fmt="${2:-iec}"
  fmt="${fmt,,}"
  if [[ ! "${fmt}" =~ ^(iec|si)$ ]]; then
    printf '[units] WARN: format must be iec or si, got: %s\n' "${2}" >&2
    return 1
  fi
  local t1 t2 t3 t4 pfx
  if [[ "${fmt}" == "si" ]]; then
    t1=1000 t2=1000000 t3=1000000000 t4=1000000000000 pfx=""
  else
    t1=1024 t2=1048576 t3=1073741824 t4=1099511627776 pfx="i"
  fi
  local th sfx q r milli d2
  if   (( bytes >= t4 )); then th="${t4}" sfx="T${pfx}B"
  elif (( bytes >= t3 )); then th="${t3}" sfx="G${pfx}B"
  elif (( bytes >= t2 )); then th="${t2}" sfx="M${pfx}B"
  elif (( bytes >= t1 )); then th="${t1}" sfx="K${pfx}B"
  else
    printf '%s B' "${bytes}"
    return 0
  fi
  q=$((bytes / th))
  r=$((bytes % th))
  # milli = whole parts x 1000 + fractional part in thousandths (< 1000)
  milli=$(( q * 1000 + (r * 1000) / th ))
  # round thousandths -> hundredths (half-up, values are non-negative here)
  d2=$(( (milli + 5) / 10 ))
  printf '%s %s' "$(_ab_units::fmt_hundredths "${d2}")" "${sfx}"
}

# ---------------------------------------------------------------------------
# ab::units::parse_human STRING
# Inverse of to_human: parse a human byte size back to whole bytes.
# Accepts an optional space between number and unit, unit spelling is
# case-insensitive, and a bare integer means plain bytes. The fractional
# result is rounded to the nearest byte.
#   "1.5 KiB" -> 1536   "10 MB" -> 10000000   "500 b" -> 500   "12345" -> 12345
# ---------------------------------------------------------------------------
ab::units::parse_human() {
  local s="${1:-}"
  s="${s//[[:space:]]/}"
  s="${s,,}"
  if [[ -z "${s}" ]]; then
    printf '[units] WARN: size string must not be empty\n' >&2
    return 1
  fi
  local num unit milli factor n
  if [[ "${s}" =~ ^([0-9]+(\.[0-9]+)?)(b|kb|mb|gb|tb|kib|mib|gib|tib)$ ]]; then
    num="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[3]}"
  elif [[ "${s}" =~ ^[0-9]+$ ]]; then
    n="$(_ab_units::gate_uint "${s}" "bytes")" || return 1
    printf '%s' "${n}"
    return 0
  else
    printf '[units] WARN: invalid size: %s (expected e.g. "1.5 KiB", "10MB", "12345")\n' "${1}" >&2
    return 1
  fi
  milli="$(_ab_units::parse_scaled "${num}" "size")" || return 1
  _ab_units::byte_factor "${unit}" || return 1
  factor="${_AB_UNITS_FACTOR}"
  _ab_units::milli_to_bytes "${milli}" "${factor}" || return 1
  printf '%s' "${_AB_UNITS_BYTES}"
}

# ---------------------------------------------------------------------------
# ab::units::convert_bytes VALUE FROM TO
# Convert a byte amount between any two byte units — SI (B KB MB GB TB) and
# IEC (KiB MiB GiB TiB) may be mixed freely. VALUE may be decimal; the output
# keeps up to 3 decimals (trailing zeros trimmed). TO=B always yields a whole
# byte count.
#   1048576 B  -> MiB : "1"        1536 B  -> KiB : "1.5"
#   1.5 GB     -> MB : "1500"      1 GiB   -> MB  : "1073.742"
# ---------------------------------------------------------------------------
ab::units::convert_bytes() {
  local value fu tu milli factor_in factor_out
  value="${1:-}"
  fu="${2:-}"
  tu="${3:-}"
  fu="${fu,,}" tu="${tu,,}"
  milli="$(_ab_units::parse_scaled "${value}" "value")" || return 1
  if (( milli < 0 )); then
    printf '[units] WARN: value must be non-negative, got: %s\n' "${value}" >&2
    return 1
  fi
  _ab_units::byte_factor "${fu}" || return 1
  factor_in="${_AB_UNITS_FACTOR}"
  _ab_units::byte_factor "${tu}" || return 1
  factor_out="${_AB_UNITS_FACTOR}"
  _ab_units::milli_to_bytes "${milli}" "${factor_in}" || return 1
  if [[ "${tu}" == "b" ]]; then
    printf '%s' "${_AB_UNITS_BYTES}"
    return 0
  fi
  # bytes -> output-unit milli: whole units x 1000 + fractional thousandths
  # (rounded half away from zero). The r*1000 term is bounded by
  # factor_out*1000 (< 2^63) and the q*1000 term by (bytes/factor_out)*1000
  # <= bytes — both overflow-safe.
  local b="${_AB_UNITS_BYTES}" q r milli_out
  q=$((b / factor_out))
  r=$((b % factor_out))
  milli_out=$(( q * 1000 + $(_ab_units::div_round $(( r * 1000 )) "${factor_out}") ))
  printf '%s' "$(_ab_units::fmt_milli "${milli_out}")"
}

# ---------------------------------------------------------------------------
# ab::units::to_duration SECONDS
# Render a second count as a compact human duration: days, hours, minutes
# and seconds — zero components are omitted, "0" prints as "0s".
#   59 -> "59s"   60 -> "1m"   3661 -> "1h 1m 1s"   90061 -> "1d 1h 1m 1s"
# ---------------------------------------------------------------------------
ab::units::to_duration() {
  local total
  total="$(_ab_units::gate_uint "${1:-}" "seconds")" || return 1
  local d=$(( total / 86400 )) h=$(( (total % 86400) / 3600 ))
  local m=$(( (total % 3600) / 60 )) s=$(( total % 60 ))
  local out="" part
  (( d > 0 )) && { part="${d}d"; out="${part}"; }
  (( h > 0 )) && { part="${h}h"; out="${out:+${out} }${part}"; }
  (( m > 0 )) && { part="${m}m"; out="${out:+${out} }${part}"; }
  (( s > 0 )) && { part="${s}s"; out="${out:+${out} }${part}"; }
  printf '%s' "${out:-0s}"
}

# ---------------------------------------------------------------------------
# ab::units::parse_duration STRING
# Inverse of to_duration: parse a human duration back to total seconds.
# Accepts compact and spaced forms ("1h1m1s" == "1h 1m 1s"), suffixes
# d/h/m/s in lowercase, and a bare integer meaning plain seconds.
#   "1h 1m 1s" -> 3661   "2d" -> 172800   "90" -> 90   "1h30m" -> 5400
# ---------------------------------------------------------------------------
ab::units::parse_duration() {
  local s="${1:-}"
  s="${s//[[:space:]]/}"
  if [[ -z "${s}" ]]; then
    printf '[units] WARN: duration string must not be empty\n' >&2
    return 1
  fi
  local rest="${s}" n u factor total=0
  # bare integer: plain seconds (no suffix)
  if [[ "${s}" =~ ^[0-9]+$ ]]; then
    printf '%s' "$(_ab_units::gate_uint "${s}" "seconds")" || return 1
    return 0
  fi
  while [[ "${rest}" =~ ^([0-9]+)([dhms])(.*)$ ]]; do
    n="${BASH_REMATCH[1]}"
    u="${BASH_REMATCH[2]}"
    rest="${BASH_REMATCH[3]}"
    case "${u}" in
      d) factor=86400 ;;
      h) factor=3600 ;;
      m) factor=60 ;;
      s) factor=1 ;;
    esac
    # string-safe range check on the raw digits BEFORE arithmetic —
    # (( )) would wrap anything beyond 2^63-1 into silent garbage
    _ab_units::check_range "${n}" "$(( _AB_UNITS_MAX / factor ))" "duration" || return 1
    n=$((10#${n}))
    if (( total > _AB_UNITS_MAX - n * factor )); then
      printf '[units] WARN: duration out of 64-bit range: %s\n' "${s}" >&2
      return 1
    fi
    total=$(( total + n * factor ))
  done
  if [[ -n "${rest}" ]]; then
    printf '[units] WARN: invalid duration: %s (expected e.g. "1h 1m 1s", "2d", "90")\n' "${1}" >&2
    return 1
  fi
  printf '%s' "${total}"
}

# ---------------------------------------------------------------------------
# ab::units::temp_convert VALUE FROM TO
# Convert a temperature between Celsius (C), Fahrenheit (F) and Kelvin (K).
# VALUE may be negative and decimal; unit letters are case-insensitive.
# Arithmetic runs in milli-degrees so results keep 3-decimal precision and
# are rounded half away from zero.
#   37 C -> F : "98.6"      98.6 F -> C : "37"      100 C -> K : "373.15"
#   -40 C -> F: "-40"       0 C -> F    : "32"      273.15 K -> C : "0"
# Pure arithmetic — values below absolute zero are NOT rejected.
# ---------------------------------------------------------------------------
ab::units::temp_convert() {
  local value fu tu milli out
  value="${1:-}"
  fu="${2:-}" tu="${3:-}"
  fu="${fu,,}" tu="${tu,,}"
  if [[ ! "${fu}" =~ ^[cfk]$ ]]; then
    printf '[units] WARN: FROM unit must be C, F or K, got: %s\n' "${2}" >&2
    return 1
  fi
  if [[ ! "${tu}" =~ ^[cfk]$ ]]; then
    printf '[units] WARN: TO unit must be C, F or K, got: %s\n' "${3}" >&2
    return 1
  fi
  milli="$(_ab_units::parse_scaled "${value}" "temperature")" || return 1
  # Keep every intermediate inside the 64-bit ceiling: the largest internal
  # multiplier is 9 (C/K -> F), so cap the input magnitude at 10^15 milli.
  local m="${milli#-}"
  if (( m > 1000000000000000 )); then
    printf '[units] WARN: temperature out of convertible range\n' >&2
    return 1
  fi
  case "${fu}-${tu}" in
    c-c | f-f | k-k)
      out="${milli}"
      ;;
    c-f)
      out=$(( $(_ab_units::div_round $(( milli * 9 )) 5) + 32000 ))
      ;;
    c-k)
      out=$(( milli + 273150 ))
      ;;
    f-c)
      out=$(_ab_units::div_round $(( (milli - 32000) * 5 )) 9)
      ;;
    f-k)
      out=$(( $(_ab_units::div_round $(( (milli - 32000) * 5 )) 9) + 273150 ))
      ;;
    k-c)
      out=$(( milli - 273150 ))
      ;;
    k-f)
      out=$(( $(_ab_units::div_round $(( (milli - 273150) * 9 )) 5) + 32000 ))
      ;;
  esac
  printf '%s' "$(_ab_units::fmt_milli "${out}")"
}
