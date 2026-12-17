#!/usr/bin/env bash
# =============================================================================
# Test Suite: units module
# Covers: to_human / parse_human / convert_bytes / to_duration /
#         parse_duration / temp_convert — happy paths, rounding edges,
#         unit-gate rejections, 64-bit overflow wrap gates, octal safety,
#         and set -e survival.
# =============================================================================

set -euo pipefail

TESTS_PASSED=0
TESTS_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✔\033[0m %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✖\033[0m %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_true() {
  local name="$1"
  shift
  "$@" 2>/dev/null && _t_ok "${name}" || _t_fail "${name}" "true" "false"
}
_t_false() {
  local name="$1"
  shift
  (! "$@" 2>/dev/null) && _t_ok "${name}" || _t_fail "${name}" "false" "true"
}
_t_hdr() { printf '\n\033[1;33m── %s ──\033[0m\n' "$1"; }

# Load runtime + units module
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import units

# ---------------------------------------------------------------------------
_t_hdr "module contract: exports"

for fn in ab::units::to_human ab::units::parse_human ab::units::convert_bytes \
          ab::units::to_duration ab::units::parse_duration ab::units::temp_convert; do
  _t_true "declared: ${fn}" declare -F "${fn}"
done

# ---------------------------------------------------------------------------
_t_hdr "to_human — iec (1024-based)"

_t_eq "0 -> 0 B"            "0 B"      "$(ab::units::to_human 0)"
_t_eq "1 -> 1 B"            "1 B"      "$(ab::units::to_human 1)"
_t_eq "999 -> 999 B"        "999 B"    "$(ab::units::to_human 999)"
_t_eq "1023 -> 1023 B"      "1023 B"   "$(ab::units::to_human 1023)"
_t_eq "1024 -> 1 KiB"       "1 KiB"    "$(ab::units::to_human 1024)"
_t_eq "1025 -> 1 KiB"       "1 KiB"    "$(ab::units::to_human 1025)"
_t_eq "1536 -> 1.5 KiB"     "1.5 KiB"  "$(ab::units::to_human 1536)"
_t_eq "1048576 -> 1 MiB"    "1 MiB"    "$(ab::units::to_human 1048576)"
_t_eq "2097150 -> 2 MiB (round)" "2 MiB" "$(ab::units::to_human 2097150)"
_t_eq "536870912 -> 512 MiB" "512 MiB" "$(ab::units::to_human 536870912)"
_t_eq "1073741824 -> 1 GiB" "1 GiB"    "$(ab::units::to_human 1073741824)"
_t_eq "34359738368 -> 32 GiB" "32 GiB" "$(ab::units::to_human 34359738368)"
_t_eq "1099511627776 -> 1 TiB" "1 TiB" "$(ab::units::to_human 1099511627776)"
_t_eq "explicit iec format" "1.5 KiB"  "$(ab::units::to_human 1536 iec)"
_t_eq "IEC uppercase accepted" "1.5 KiB" "$(ab::units::to_human 1536 IEC)"

# ---------------------------------------------------------------------------
_t_hdr "to_human — si (1000-based)"

_t_eq "500 -> 500 B"        "500 B"    "$(ab::units::to_human 500 si)"
_t_eq "1000 -> 1 KB"        "1 KB"     "$(ab::units::to_human 1000 si)"
_t_eq "1500 -> 1.5 KB"      "1.5 KB"   "$(ab::units::to_human 1500 si)"
_t_eq "1000000 -> 1 MB"     "1 MB"     "$(ab::units::to_human 1000000 si)"
_t_eq "999999999 -> 1000 MB (round)" "1000 MB" "$(ab::units::to_human 999999999 si)"
_t_eq "1e12 -> 1 TB"        "1 TB"     "$(ab::units::to_human 1000000000000 si)"

# ---------------------------------------------------------------------------
_t_hdr "to_human — octal safety and gates"

_t_eq "010 is decimal 10, not octal 8" "10 B" "$(ab::units::to_human 010)"
_t_eq "007 is decimal 7"    "7 B"      "$(ab::units::to_human 007)"
_t_false "rejects: abc"     ab::units::to_human "abc"
_t_false "rejects: -5"      ab::units::to_human -5
_t_false "rejects: 1.5"     ab::units::to_human 1.5
_t_false "rejects: empty"   ab::units::to_human ""
_t_false "rejects: bad format" ab::units::to_human 1536 banana
_t_false "rejects: 20-digit overflow" ab::units::to_human 99999999999999999999
_t_true "max int64 still formats" ab::units::to_human 9223372036854775807

# ---------------------------------------------------------------------------
_t_hdr "parse_human — unit spelling, spacing, case"

_t_eq "'1.5 KiB'"           "1536"         "$(ab::units::parse_human "1.5 KiB")"
_t_eq "'10MB' (no space)"   "10000000"     "$(ab::units::parse_human "10MB")"
_t_eq "'10 MB' (space)"     "10000000"     "$(ab::units::parse_human "10 MB")"
_t_eq "'  10  MB ' (messy spacing)" "10000000" "$(ab::units::parse_human "  10  MB ")"
_t_eq "'12345' bare bytes"  "12345"        "$(ab::units::parse_human "12345")"
_t_eq "'0.5 GiB'"           "536870912"    "$(ab::units::parse_human "0.5 GiB")"
_t_eq "'1.1 KiB' -> 1126 (round to byte)" "1126" "$(ab::units::parse_human "1.1 KiB")"
_t_eq "'2 TiB'"             "2199023255552" "$(ab::units::parse_human "2 TiB")"
_t_eq "'500 b' lowercase"   "500"          "$(ab::units::parse_human "500 b")"
_t_eq "'1kb' compact lower" "1000"         "$(ab::units::parse_human "1kb")"
_t_eq "'1 KIB' uppercase"   "1024"         "$(ab::units::parse_human "1 KIB")"
_t_eq "'1.5 KB' si"         "1500"         "$(ab::units::parse_human "1.5 KB")"
_t_eq "'1 MiB'"             "1048576"      "$(ab::units::parse_human "1 MiB")"
_t_eq "'0 B'"               "0"            "$(ab::units::parse_human "0 B")"

_t_false "rejects: '1 XB' unknown unit" ab::units::parse_human "1 XB"
_t_false "rejects: empty"               ab::units::parse_human ""
_t_false "rejects: '-5 KB' negative"    ab::units::parse_human "-5 KB"
_t_false "rejects: 'KB' no number"      ab::units::parse_human "KB"
_t_false "rejects: '1.5' bare decimal"  ab::units::parse_human "1.5"
_t_false "rejects: 20-digit overflow"   ab::units::parse_human "99999999999999999999 KiB"

# ---------------------------------------------------------------------------
_t_hdr "to_human <-> parse_human round-trips (exact-representable)"

_t_eq "1536 round-trips"    "1536"          "$(ab::units::parse_human "$(ab::units::to_human 1536)")"
_t_eq "1048576 round-trips" "1048576"       "$(ab::units::parse_human "$(ab::units::to_human 1048576)")"
_t_eq "1099511627776 round-trips" "1099511627776" "$(ab::units::parse_human "$(ab::units::to_human 1099511627776)")"
_t_eq "0 round-trips"       "0"             "$(ab::units::parse_human "$(ab::units::to_human 0)")"
_t_eq "500 round-trips"     "500"           "$(ab::units::parse_human "$(ab::units::to_human 500)")"

# ---------------------------------------------------------------------------
_t_hdr "convert_bytes — SI/IEC mixed"

_t_eq "1048576 B -> MiB"    "1"          "$(ab::units::convert_bytes 1048576 B MiB)"
_t_eq "1536 B -> KiB"       "1.5"        "$(ab::units::convert_bytes 1536 B KiB)"
_t_eq "1.5 GB -> MB"        "1500"       "$(ab::units::convert_bytes 1.5 GB MB)"
_t_eq "1 GiB -> MB"         "1073.742"   "$(ab::units::convert_bytes 1 GiB MB)"
_t_eq "5000000 B -> GB"     "0.005"      "$(ab::units::convert_bytes 5000000 B GB)"
_t_eq "1 KB -> B"           "1000"       "$(ab::units::convert_bytes 1 KB B)"
_t_eq "2 KiB -> B"          "2048"       "$(ab::units::convert_bytes 2 KiB B)"
_t_eq "1.5 KiB -> B"        "1536"       "$(ab::units::convert_bytes 1.5 KiB B)"
_t_eq "0 B -> KiB"          "0"          "$(ab::units::convert_bytes 0 B KiB)"
_t_eq "1 TB -> GB"          "1000"       "$(ab::units::convert_bytes 1 TB GB)"
_t_eq "1 TiB -> GiB"        "1024"       "$(ab::units::convert_bytes 1 TiB GiB)"
_t_eq "3 GB -> B"           "3000000000" "$(ab::units::convert_bytes 3 GB B)"
_t_eq "1 KiB -> KB"         "1.024"      "$(ab::units::convert_bytes 1 KiB KB)"
_t_eq "unit case-insensitive" "2048"     "$(ab::units::convert_bytes 2 kib b)"

_t_false "rejects: -5 KiB"  ab::units::convert_bytes -5 KiB B
_t_false "rejects: bad unit ZZ" ab::units::convert_bytes 5 B ZZ
_t_false "rejects: non-numeric value" ab::units::convert_bytes abc B KiB

# ---------------------------------------------------------------------------
_t_hdr "to_duration"

_t_eq "0"                   "0s"            "$(ab::units::to_duration 0)"
_t_eq "59"                  "59s"           "$(ab::units::to_duration 59)"
_t_eq "60"                  "1m"            "$(ab::units::to_duration 60)"
_t_eq "61"                  "1m 1s"         "$(ab::units::to_duration 61)"
_t_eq "3600"                "1h"            "$(ab::units::to_duration 3600)"
_t_eq "3661"                "1h 1m 1s"      "$(ab::units::to_duration 3661)"
_t_eq "5400"                "1h 30m"        "$(ab::units::to_duration 5400)"
_t_eq "86400"               "1d"            "$(ab::units::to_duration 86400)"
_t_eq "86401"               "1d 1s"         "$(ab::units::to_duration 86401)"
_t_eq "89999"               "1d 59m 59s"    "$(ab::units::to_duration 89999)"
_t_eq "90061"               "1d 1h 1m 1s"   "$(ab::units::to_duration 90061)"
_t_eq "010 octal-safe"      "10s"           "$(ab::units::to_duration 010)"

_t_false "rejects: -1"      ab::units::to_duration -1
_t_false "rejects: abc"     ab::units::to_duration abc
_t_false "rejects: 1.5"     ab::units::to_duration 1.5

# ---------------------------------------------------------------------------
_t_hdr "parse_duration"

_t_eq "'90' bare seconds"   "90"     "$(ab::units::parse_duration "90")"
_t_eq "'0'"                 "0"      "$(ab::units::parse_duration "0")"
_t_eq "'1h 1m 1s' spaced"   "3661"   "$(ab::units::parse_duration "1h 1m 1s")"
_t_eq "'1h1m1s' compact"    "3661"   "$(ab::units::parse_duration "1h1m1s")"
_t_eq "'2d'"                "172800" "$(ab::units::parse_duration "2d")"
_t_eq "'1h30m'"             "5400"   "$(ab::units::parse_duration "1h30m")"
_t_eq "'30s'"               "30"     "$(ab::units::parse_duration "30s")"
_t_eq "'1d 0h 0m 0s'"       "86400"  "$(ab::units::parse_duration "1d 0h 0m 0s")"
_t_eq "'007s' octal-safe"   "7"      "$(ab::units::parse_duration "007s")"

_t_false "rejects: '1h2x'"  ab::units::parse_duration "1h2x"
_t_false "rejects: empty"   ab::units::parse_duration ""
_t_false "rejects: '1.5h'"  ab::units::parse_duration "1.5h"
_t_false "rejects: '1H' uppercase" ab::units::parse_duration "1H"
_t_false "rejects: 'h' no number"  ab::units::parse_duration "h"
_t_false "rejects: '1m1' dangling digits" ab::units::parse_duration "1m1"
_t_false "rejects: 20-digit overflow" ab::units::parse_duration "99999999999999999999d"

# ---------------------------------------------------------------------------
_t_hdr "duration round-trips"

for secs in 0 1 59 60 61 3661 90061 86400 5400; do
  _t_eq "round-trip ${secs}s" "${secs}" \
    "$(ab::units::parse_duration "$(ab::units::to_duration "${secs}")")"
done

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — C -> F"

_t_eq "37 C -> F"           "98.6"   "$(ab::units::temp_convert 37 C F)"
_t_eq "0 C -> F"            "32"     "$(ab::units::temp_convert 0 C F)"
_t_eq "100 C -> F"          "212"    "$(ab::units::temp_convert 100 C F)"
_t_eq "-40 C -> F"          "-40"    "$(ab::units::temp_convert -40 C F)"
_t_eq "-40.5 C -> F"        "-40.9"  "$(ab::units::temp_convert -40.5 C F)"
_t_eq "37.555 C -> F"       "99.599" "$(ab::units::temp_convert 37.555 C F)"

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — F -> C"

_t_eq "98.6 F -> C"         "37"     "$(ab::units::temp_convert 98.6 F C)"
_t_eq "32 F -> C"           "0"      "$(ab::units::temp_convert 32 F C)"
_t_eq "212 F -> C"          "100"    "$(ab::units::temp_convert 212 F C)"

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — C <-> K"

_t_eq "0 C -> K"            "273.15"  "$(ab::units::temp_convert 0 C K)"
_t_eq "100 C -> K"          "373.15"  "$(ab::units::temp_convert 100 C K)"
_t_eq "-273.15 C -> K"      "0"       "$(ab::units::temp_convert -273.15 C K)"
_t_eq "273.15 K -> C"       "0"       "$(ab::units::temp_convert 273.15 K C)"
_t_eq "373.15 K -> C"       "100"     "$(ab::units::temp_convert 373.15 K C)"
_t_eq "0 K -> C"            "-273.15" "$(ab::units::temp_convert 0 K C)"

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — F <-> K"

_t_eq "32 F -> K"           "273.15" "$(ab::units::temp_convert 32 F K)"
_t_eq "212 F -> K"          "373.15" "$(ab::units::temp_convert 212 F K)"
_t_eq "273.15 K -> F"       "32"     "$(ab::units::temp_convert 273.15 K F)"
_t_eq "310.15 K -> F"       "98.6"   "$(ab::units::temp_convert 310.15 K F)"

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — identity, case, octal safety"

_t_eq "36.6 c -> c"         "36.6"   "$(ab::units::temp_convert 36.6 c c)"
_t_eq "98.6 F -> f"         "98.6"   "$(ab::units::temp_convert 98.6 F f)"
_t_eq "0 K -> k"            "0"      "$(ab::units::temp_convert 0 K k)"
_t_eq "010 C -> F is 50"    "50"     "$(ab::units::temp_convert 010 C F)"

# ---------------------------------------------------------------------------
_t_hdr "temp_convert — gates"

_t_false "rejects: bad FROM unit"  ab::units::temp_convert 37 X F
_t_false "rejects: bad TO unit"    ab::units::temp_convert 37 C X
_t_false "rejects: non-numeric"    ab::units::temp_convert abc C F
_t_false "rejects: 10^15+ overflow" ab::units::temp_convert 1000000000000001 C F

# ---------------------------------------------------------------------------
_t_hdr "set -e survival — failures must return rc=1, never abort"

_t_true "invalid input under if-condition survives" bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast" AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import units
  if ab::units::to_human abc; then exit 1; fi
  ab::units::parse_human "bad!!" && exit 1
  ab::units::temp_convert 5 C Q || true
  exit 0'
_t_true "valid call inside command substitution under set -e" bash -c '
  set -euo pipefail
  AB_BOOT_MODE="fast" AB_PLUGINS_ENABLED=0
  source "'"${AB_ROOT_DIR}"'/astrabash.sh"
  ab::import units
  x="$(ab::units::to_human 1536)"
  [[ "$x" == "1.5 KiB" ]] || exit 1
  y="$(ab::units::convert_bytes 2 KiB B)"
  [[ "$y" == "2048" ]] || exit 1
  exit 0'

# ---------------------------------------------------------------------------
printf '\n'
if (( TESTS_FAILED == 0 )); then
  printf '\033[0;32m✔ units: ALL %d PASSED\033[0m\n' "${TESTS_PASSED}"
  exit 0
else
  printf '\033[0;31m✖ units: %d passed, %d FAILED\033[0m\n' "${TESTS_PASSED}" "${TESTS_FAILED}"
  exit 1
fi
