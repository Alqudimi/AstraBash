#!/usr/bin/env bash
# verify_units_doc.sh — mechanically verify every example claim in
# docs/api/modules/units.md against the real module behavior.
# House standard (see verify_log_doc.sh / verify_crypto_clipboard_docs.sh):
# documentation that documents an output must be re-executed at publish time.
set -euo pipefail

AB_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASSED=0
FAILED=0

# Load runtime + units (fresh shell semantics like a reader would have)
AB_BOOT_MODE="fast"
AB_PLUGINS_ENABLED=0
source "${AB_ROOT_DIR}/astrabash.sh"
ab::import units

expect() { # expect <label> <expected> <actual>
  if [[ "$2" == "$3" ]]; then
    PASSED=$((PASSED + 1))
  else
    FAILED=$((FAILED + 1))
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
  fi
}

expect_rc1() { # expect_rc1 <label> <command...>
  if "$2" "${@:3}" 2>/dev/null; then
    FAILED=$((FAILED + 1))
    printf 'FAIL %s\n  expected rc=1, got rc=0\n' "$1"
  else
    PASSED=$((PASSED + 1))
  fi
}

# ---------------------------------------------------------------------------
# Quick Start block
# ---------------------------------------------------------------------------
expect "qs: to_human 1536"        "1.5 KiB"   "$(ab::units::to_human 1536)"
expect "qs: parse_human 1.5 KiB"  "1536"      "$(ab::units::parse_human "1.5 KiB")"
expect "qs: to_duration 3661"     "1h 1m 1s"  "$(ab::units::to_duration 3661)"
expect "qs: parse_duration"       "3661"      "$(ab::units::parse_duration "1h 1m 1s")"
expect "qs: temp 37 C F"          "98.6"      "$(ab::units::temp_convert 37 C F)"

# ---------------------------------------------------------------------------
# to_human section (every documented line)
# ---------------------------------------------------------------------------
expect "to_human 0"               "0 B"       "$(ab::units::to_human 0)"
expect "to_human 999"             "999 B"     "$(ab::units::to_human 999)"
expect "to_human 1024"            "1 KiB"     "$(ab::units::to_human 1024)"
expect "to_human 1536"            "1.5 KiB"   "$(ab::units::to_human 1536)"
expect "to_human 1048576"         "1 MiB"     "$(ab::units::to_human 1048576)"
expect "to_human 34359738368"     "32 GiB"    "$(ab::units::to_human 34359738368)"
expect "to_human 1099511627776"   "1 TiB"     "$(ab::units::to_human 1099511627776)"
expect "to_human 1500 si"         "1.5 KB"    "$(ab::units::to_human 1500 si)"
expect "to_human 1500 default"    "1.46 KiB"  "$(ab::units::to_human 1500)"

# ---------------------------------------------------------------------------
# parse_human section
# ---------------------------------------------------------------------------
expect "parse_human 1.5 KiB"      "1536"      "$(ab::units::parse_human "1.5 KiB")"
expect "parse_human 10MB"         "10000000"  "$(ab::units::parse_human "10MB")"
expect "parse_human 10 MB"        "10000000"  "$(ab::units::parse_human "10 MB")"
expect "parse_human 0.5 GiB"      "536870912" "$(ab::units::parse_human "0.5 GiB")"
expect "parse_human 12345"        "12345"     "$(ab::units::parse_human "12345")"
expect "parse_human 1.1 KiB"      "1126"      "$(ab::units::parse_human "1.1 KiB")"

# ---------------------------------------------------------------------------
# convert_bytes section
# ---------------------------------------------------------------------------
expect "convert 1048576 B MiB"    "1"         "$(ab::units::convert_bytes 1048576 B MiB)"
expect "convert 1.5 GB MB"        "1500"      "$(ab::units::convert_bytes 1.5 GB MB)"
expect "convert 1 GiB MB"         "1073.742"  "$(ab::units::convert_bytes 1 GiB MB)"
expect "convert 1 KiB KB"         "1.024"     "$(ab::units::convert_bytes 1 KiB KB)"
expect "convert 3 GB B"           "3000000000" "$(ab::units::convert_bytes 3 GB B)"
expect "convert 5000000 B GB"     "0.005"     "$(ab::units::convert_bytes 5000000 B GB)"

# ---------------------------------------------------------------------------
# duration sections
# ---------------------------------------------------------------------------
expect "to_duration 0"            "0s"        "$(ab::units::to_duration 0)"
expect "to_duration 59"           "59s"       "$(ab::units::to_duration 59)"
expect "to_duration 60"           "1m"        "$(ab::units::to_duration 60)"
expect "to_duration 3661"         "1h 1m 1s"  "$(ab::units::to_duration 3661)"
expect "to_duration 86401"        "1d 1s"     "$(ab::units::to_duration 86401)"
expect "to_duration 90061"        "1d 1h 1m 1s" "$(ab::units::to_duration 90061)"
expect "parse_duration 90"        "90"        "$(ab::units::parse_duration "90")"
expect "parse_duration 1h 1m 1s"  "3661"      "$(ab::units::parse_duration "1h 1m 1s")"
expect "parse_duration 1h30m"     "5400"      "$(ab::units::parse_duration "1h30m")"
expect "parse_duration 2d"        "172800"    "$(ab::units::parse_duration "2d")"

# duration round-trip claim: exact for every integer second count
for s in 0 1 59 60 61 3661 5400 86400 86401 90061 172800; do
  expect "duration round-trip ${s}" "${s}" \
    "$(ab::units::parse_duration "$(ab::units::to_duration "${s}")")"
done

# ---------------------------------------------------------------------------
# temperature section
# ---------------------------------------------------------------------------
expect "temp 37 C F"              "98.6"      "$(ab::units::temp_convert 37 C F)"
expect "temp 98.6 F C"            "37"        "$(ab::units::temp_convert 98.6 F C)"
expect "temp 100 C K"             "373.15"    "$(ab::units::temp_convert 100 C K)"
expect "temp 273.15 K C"          "0"         "$(ab::units::temp_convert 273.15 K C)"
expect "temp 32 F K"              "273.15"    "$(ab::units::temp_convert 32 F K)"
expect "temp 310.15 K F"          "98.6"      "$(ab::units::temp_convert 310.15 K F)"
expect "temp -40 C F"             "-40"       "$(ab::units::temp_convert -40 C F)"
expect "temp identity 36.6 c c"   "36.6"      "$(ab::units::temp_convert 36.6 c c)"

# ---------------------------------------------------------------------------
# error-handling section: the exact fallback script from the page
# ---------------------------------------------------------------------------
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
sed "s|/path/to/astrabash.sh|${AB_ROOT_DIR}/astrabash.sh|" > "${WORK}/err_example.sh" <<'PAGE'
#!/usr/bin/env bash
set -euo pipefail
source __ROOT__/astrabash.sh
ab::import units

if ! size="$(ab::units::parse_human "1 XB" 2>/dev/null)"; then
  echo "invalid size, falling back to 0"
  size=0
fi
echo "size=${size}"

ab::units::to_duration "1h2x" || echo "invalid duration, continuing"
PAGE
sed -i "s|__ROOT__|${AB_ROOT_DIR}|" "${WORK}/err_example.sh"
ERR_OUT="$(bash "${WORK}/err_example.sh" 2>/dev/null)"
expect "error example: fallback line" "invalid size, falling back to 0" "$(printf '%s\n' "${ERR_OUT}" | sed -n 1p)"
expect "error example: size line"     "size=0"                          "$(printf '%s\n' "${ERR_OUT}" | sed -n 2p)"
expect "error example: duration line" "invalid duration, continuing"    "$(printf '%s\n' "${ERR_OUT}" | sed -n 3p)"

# gate rejections documented in prose
expect_rc1 "reject unknown unit"     ab::units::parse_human "1 XB"
expect_rc1 "reject uppercase suffix" ab::units::parse_duration "1H"
expect_rc1 "reject negative bytes"   ab::units::convert_bytes -5 KiB B

# ---------------------------------------------------------------------------
printf '\n'
if (( FAILED == 0 )); then
  printf 'verify_units_doc: ALL %d CHECKS PASSED\n' "${PASSED}"
  exit 0
else
  printf 'verify_units_doc: %d passed, %d FAILED\n' "${PASSED}" "${FAILED}"
  exit 1
fi
