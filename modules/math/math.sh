#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: math — Mathematics
# =============================================================================
# Strategy:
#   - Integer arithmetic: pure bash (( )) — zero subprocesses
#   - Float arithmetic: awk (one subprocess, highly portable)
#   - No bc dependency (reduces portability requirements)
# =============================================================================

[[ -n "${_AB_MOD_MATH_LOADED:-}" ]] && return 0
readonly _AB_MOD_MATH_LOADED=1

# ---------------------------------------------------------------------------
# Integer arithmetic (pure bash — zero overhead)
# ---------------------------------------------------------------------------

ab::math::add() { printf '%d' $((${1} + ${2})); }
ab::math::sub() { printf '%d' $((${1} - ${2})); }
ab::math::mul() { printf '%d' $((${1} * ${2})); }
ab::math::mod() { printf '%d' $((${1} % ${2})); }

ab::math::div() {
  # Integer division; use awk for float result
  if [[ "$1" =~ \. || "$2" =~ \. ]]; then
    awk "BEGIN { printf \"%.10g\", ${1} / ${2} }"
  else
    printf '%d' $((${1} / ${2}))
  fi
}

ab::math::pow() {
  local base="$1" exp="$2"
  if [[ "${exp}" =~ ^[0-9]+$ ]] && ((exp >= 0)); then
    local result=1 i
    for ((i = 0; i < exp; i++)); do ((result *= base)); done
    printf '%d' "${result}"
  else
    awk "BEGIN { printf \"%.10g\", ${base}^${exp} }"
  fi
}

ab::math::abs() {
  local n="$1"
  if ((n < 0)); then
    n=$((-n))
  fi
  printf '%d' "${n}"
}

ab::math::min() { ((${1} < ${2})) && printf '%d' "${1}" || printf '%d' "${2}"; }
ab::math::max() { ((${1} > ${2})) && printf '%d' "${1}" || printf '%d' "${2}"; }

ab::math::clamp() {
  local val="$1" lo="$2" hi="$3"
  if ((val < lo)); then
    val="${lo}"
  fi
  if ((val > hi)); then
    val="${hi}"
  fi
  printf '%d' "${val}"
}

# ---------------------------------------------------------------------------
# Float arithmetic (awk — single subprocess)
# ---------------------------------------------------------------------------

ab::math::floor() {
  awk "BEGIN { x=${1}; printf \"%d\", (x>=0) ? int(x) : int(x)-1 }"
}

ab::math::ceil() {
  awk "BEGIN { x=${1}; printf \"%d\", (x==int(x)) ? x : int(x)+1 }"
}

ab::math::round() {
  local prec="${2:-0}"
  awk "BEGIN { printf \"%.${prec}f\", ${1} }"
}

ab::math::sqrt() {
  awk "BEGIN { printf \"%.10g\", sqrt(${1}) }"
}

ab::math::log() {
  local base="${2:-}"
  if [[ -z "${base}" ]]; then
    awk "BEGIN { printf \"%.10g\", log(${1}) }"
  else
    awk "BEGIN { printf \"%.10g\", log(${1})/log(${base}) }"
  fi
}

ab::math::percent() {
  awk "BEGIN { printf \"%.2f\", (${1}/${2})*100 }"
}

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

ab::math::is_int() { [[ "$1" =~ ^-?[0-9]+$ ]]; }
ab::math::is_float() { [[ "$1" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; }

# ---------------------------------------------------------------------------
# Random
# ---------------------------------------------------------------------------

ab::math::random() {
  if [[ "${AB_SHELL}" == "bash" ]]; then
    printf '%d' "${RANDOM}"
  else
    printf '%d' "$((RANDOM))"
  fi
}

ab::math::random_range() {
  local lo="${1:-0}" hi="${2:-100}"
  printf '%d' $((lo + RANDOM % (hi - lo + 1)))
}

# ---------------------------------------------------------------------------
# Statistics (operates on space-separated numbers as arguments)
# ---------------------------------------------------------------------------

ab::math::sum() {
  local total=0 n
  for n in "$@"; do total=$((total + n)); done
  printf '%d' "${total}"
}

ab::math::avg() {
  if (($# == 0)); then
    printf '0'
    return
  fi
  local total=0 n
  for n in "$@"; do total=$((total + n)); done
  awk "BEGIN { printf \"%.6g\", ${total}/$# }"
}

ab::math::median() {
  local -a sorted=()
  # Sort numerically. mapfile (NOT "read -ra": it consumes only the FIRST
  # line of the stream, which made every median beyond one value wrong —
  # fixed in 2.3.7 with a regression assertion in tests/modules/test_math.sh).
  mapfile -t sorted < <(printf '%d\n' "$@" | sort -n)
  local count="${#sorted[@]}"
  [[ "${count}" -eq 0 ]] && { printf '0'; return; }
  local mid=$((count / 2))
  if ((count % 2 == 1)); then
    printf '%d' "${sorted[$mid]}"
  else
    awk "BEGIN { printf \"%.6g\", (${sorted[$((mid - 1))]}+${sorted[$mid]})/2 }"
  fi
}

ab::math::gcd() {
  local a="$1" b="$2"
  while ((b != 0)); do
    local t="${b}"
    b=$((a % b))
    a="${t}"
  done
  printf '%d' "${a}"
}

ab::math::lcm() {
  local a="$1" b="$2"
  local g
  g="$(ab::math::gcd "${a}" "${b}")"
  printf '%d' $((a / g * b))
}

# ---------------------------------------------------------------------------
# Base conversion
# ---------------------------------------------------------------------------

ab::math::to_hex() {
  printf '%x' "${1}"
}

ab::math::from_hex() {
  printf '%d' "0x${1}"
}

ab::math::to_binary() {
  local n="${1}" bin=""
  while ((n > 0)); do
    bin=$((n % 2))${bin}
    n=$((n / 2))
  done
  printf '%s' "${bin:-0}"
}

ab::math::from_binary() {
  printf '%d' "$((2#${1}))"
}

ab::math::to_octal() {
  printf '%o' "${1}"
}

ab::math::to_human_bytes() {
  local bytes="${1}" prec="${2:-1}"
  if ((bytes >= 1073741824)); then
    awk "BEGIN { printf \"%.${prec}fGB\", ${bytes}/1073741824 }"
  elif ((bytes >= 1048576)); then
    awk "BEGIN { printf \"%.${prec}fMB\", ${bytes}/1048576 }"
  elif ((bytes >= 1024)); then
    awk "BEGIN { printf \"%.${prec}fKB\", ${bytes}/1024 }"
  else
    printf '%dB' "${bytes}"
  fi
}

ab::math::from_human_bytes() {
  local input="${1^^}"
  local num="${input%%[KMGTP]*}"
  case "${input}" in
    *G*) printf '%d' "$(awk "BEGIN{printf \"%d\",${num}*1073741824}")" ;;
    *M*) printf '%d' "$(awk "BEGIN{printf \"%d\",${num}*1048576}")" ;;
    *K*) printf '%d' "$(awk "BEGIN{printf \"%d\",${num}*1024}")" ;;
    *) printf '%d' "${num}" ;;
  esac
}
