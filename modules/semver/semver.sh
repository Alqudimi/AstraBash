#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: semver — Semantic Versioning
# =============================================================================
# Full semver 2.0.0 implementation in pure shell:
#   https://semver.org/
#
# Supported version formats:
#   1.2.3
#   1.2.3-alpha.1
#   1.2.3-beta.2+build.20240101
#   v1.2.3  (v-prefix stripped automatically)
#
# Range operators (satisfies):
#   =1.2.3   exact match
#   >1.2.3   greater than
#   >=1.2.3  greater than or equal
#   <1.2.3   less than
#   <=1.2.3  less than or equal
#   ^1.2.3   compatible with (same major, >= minor.patch)
#   ~1.2.3   approximately (same major.minor, >= patch)
#   1.2.x    wildcard patch
#   1.x      wildcard minor+patch
#   *        any version
# =============================================================================

[[ -n "${_AB_MOD_SEMVER_LOADED:-}" ]] && return 0
readonly _AB_MOD_SEMVER_LOADED=1

# ---------------------------------------------------------------------------
# ab::semver::strip_prefix VERSION
# Remove leading 'v' or 'V' prefix.
# ---------------------------------------------------------------------------
ab::semver::strip_prefix() {
  local v="$1"
  v="${v#v}" v="${v#V}"
  printf '%s' "${v}"
}

# ---------------------------------------------------------------------------
# ab::semver::valid VERSION
# Returns 0 if VERSION is a valid semver string.
# ---------------------------------------------------------------------------
ab::semver::valid() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  # Semver regex: MAJOR.MINOR.PATCH[-PRERELEASE][+BUILD]
  [[ "${v}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9._-]+)?(\+[a-zA-Z0-9._-]+)?$ ]]
}

# ---------------------------------------------------------------------------
# ab::semver::parse VERSION
# Print parsed components: MAJOR MINOR PATCH PRERELEASE BUILD
# (space-separated on a single line)
# ---------------------------------------------------------------------------
ab::semver::parse() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  if ! ab::semver::valid "${v}"; then
    printf '[semver] invalid version: %s\n' "${1}" >&2
    return 1
  fi
  local core="${v%%[+-]*}"
  local rest="${v#${core}}"
  local pre="" build=""
  if [[ "${rest}" == -* ]]; then
    rest="${rest#-}"
    if [[ "${rest}" == *+* ]]; then
      pre="${rest%%+*}"
      build="${rest#*+}"
    else
      pre="${rest}"
    fi
  elif [[ "${rest}" == +* ]]; then
    build="${rest#+}"
  fi
  local major="${core%%.*}"
  local minpatch="${core#*.}"
  local minor="${minpatch%%.*}"
  local patch="${minpatch#*.}"
  printf '%s %s %s %s %s\n' "${major}" "${minor}" "${patch}" "${pre}" "${build}"
}

# ---------------------------------------------------------------------------
# Component extractors
# ---------------------------------------------------------------------------
ab::semver::major() {
  local parsed
  parsed="$(ab::semver::parse "${1}")" || return 1
  printf '%s' "${parsed%% *}"
}

ab::semver::minor() {
  local parsed
  parsed="$(ab::semver::parse "${1}")" || return 1
  # shellcheck disable=SC2206
  local parts=(${parsed})
  printf '%s' "${parts[1]}"
}

ab::semver::patch() {
  local parsed
  parsed="$(ab::semver::parse "${1}")" || return 1
  # shellcheck disable=SC2206
  local parts=(${parsed})
  printf '%s' "${parts[2]}"
}

ab::semver::prerelease() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  ab::semver::valid "${v}" || return 1
  if [[ "${v}" == *"-"* ]]; then
    local pre="${v#*-}"
    printf '%s' "${pre%%+*}"
  fi
}

ab::semver::build() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  ab::semver::valid "${v}" || return 1
  [[ "${v}" == *"+"* ]] && printf '%s' "${v##*+}" || true
}

# ---------------------------------------------------------------------------
# ab::semver::compare V1 V2
# Compare two semver strings.
# Prints: -1 (V1 < V2), 0 (V1 == V2), 1 (V1 > V2)
# Pre-release lowers precedence per semver spec.
# ---------------------------------------------------------------------------
ab::semver::compare() {
  local v1 v2
  v1="$(ab::semver::strip_prefix "${1}")"
  v2="$(ab::semver::strip_prefix "${2}")"

  local p1 p2
  p1="$(ab::semver::parse "${v1}")" || return 1
  p2="$(ab::semver::parse "${v2}")" || return 1

  # shellcheck disable=SC2206
  local parts1=(${p1}) parts2=(${p2})
  local maj1="${parts1[0]}" min1="${parts1[1]}" pat1="${parts1[2]}" pre1="${parts1[3]:-}"
  local maj2="${parts2[0]}" min2="${parts2[1]}" pat2="${parts2[2]}" pre2="${parts2[3]:-}"

  # Compare numeric core — unrolled to avoid eval and (( i++ )) pitfalls
  if ((maj1 < maj2)); then
    printf '%d' -1
    return 0
  elif ((maj1 > maj2)); then
    printf '%d' 1
    return 0
  fi
  if ((min1 < min2)); then
    printf '%d' -1
    return 0
  elif ((min1 > min2)); then
    printf '%d' 1
    return 0
  fi
  if ((pat1 < pat2)); then
    printf '%d' -1
    return 0
  elif ((pat1 > pat2)); then
    printf '%d' 1
    return 0
  fi

  # Core equal — compare pre-release
  # No pre-release > has pre-release (per semver spec: 1.0.0 > 1.0.0-alpha)
  if [[ -z "${pre1}" && -n "${pre2}" ]]; then
    printf '%d' 1
    return 0
  fi
  if [[ -n "${pre1}" && -z "${pre2}" ]]; then
    printf '%d' -1
    return 0
  fi
  if [[ -z "${pre1}" && -z "${pre2}" ]]; then
    printf '%d' 0
    return 0
  fi

  # Both have pre-release: compare dot-separated identifiers
  local IFS='.'
  # shellcheck disable=SC2206
  local ids1=(${pre1}) ids2=(${pre2})
  local max_i=$((${#ids1[@]} > ${#ids2[@]} ? ${#ids1[@]} : ${#ids2[@]}))
  local i
  for ((i = 0; i < max_i; i++)); do
    local id1="${ids1[$i]:-}" id2="${ids2[$i]:-}"
    # Missing identifier → the shorter one is less
    if [[ -z "${id1}" ]]; then
      printf '%d' -1
      return 0
    fi
    if [[ -z "${id2}" ]]; then
      printf '%d' 1
      return 0
    fi

    # Both numeric: integer comparison
    if [[ "${id1}" =~ ^[0-9]+$ && "${id2}" =~ ^[0-9]+$ ]]; then
      if ((id1 < id2)); then
        printf '%d' -1
        return 0
      elif ((id1 > id2)); then
        printf '%d' 1
        return 0
      fi
    else
      # Lexicographic
      if [[ "${id1}" < "${id2}" ]]; then
        printf '%d' -1
        return 0
      elif [[ "${id1}" > "${id2}" ]]; then
        printf '%d' 1
        return 0
      fi
    fi
  done

  printf '%d' 0
}

# ---------------------------------------------------------------------------
# Comparison shorthands
# ---------------------------------------------------------------------------
ab::semver::eq() { [[ "$(ab::semver::compare "$1" "$2")" == "0" ]]; }
ab::semver::ne() { [[ "$(ab::semver::compare "$1" "$2")" != "0" ]]; }
ab::semver::gt() { [[ "$(ab::semver::compare "$1" "$2")" == "1" ]]; }
ab::semver::lt() { [[ "$(ab::semver::compare "$1" "$2")" == "-1" ]]; }
ab::semver::gte() {
  local c
  c="$(ab::semver::compare "$1" "$2")"
  [[ "${c}" == "0" || "${c}" == "1" ]]
}
ab::semver::lte() {
  local c
  c="$(ab::semver::compare "$1" "$2")"
  [[ "${c}" == "0" || "${c}" == "-1" ]]
}

# ---------------------------------------------------------------------------
# ab::semver::satisfies VERSION RANGE
# Check if VERSION satisfies a range expression.
# Range: =V, >V, >=V, <V, <=V, ^V, ~V, x.y.*, *, x.*
# Multiple ranges separated by || (OR) or space-AND not yet supported.
# ---------------------------------------------------------------------------
ab::semver::satisfies() {
  local version="$1" range="$2"
  local v
  v="$(ab::semver::strip_prefix "${version}")"

  # Wildcard
  if [[ "${range}" == "*" || "${range}" == "x" ]]; then
    return 0
  fi

  # Caret range: ^1.2.3 → >=1.2.3 <2.0.0
  if [[ "${range}" == ^* ]]; then
    local rv="${range#^}"
    rv="$(ab::semver::strip_prefix "${rv}")"
    local maj
    maj="$(ab::semver::major "${rv}")"
    ab::semver::gte "${v}" "${rv}" && ab::semver::lt "${v}" "$((maj + 1)).0.0"
    return $?
  fi

  # Tilde range: ~1.2.3 → >=1.2.3 <1.3.0
  # Note: "~"* keeps the tilde literal (unquoted ~ in [[ == ]] triggers tilde expansion)
  if [[ "${range}" == "~"* ]]; then
    local rv="${range#'~'}"
    rv="$(ab::semver::strip_prefix "${rv}")"
    local maj min
    maj="$(ab::semver::major "${rv}")"
    min="$(ab::semver::minor "${rv}")"
    ab::semver::gte "${v}" "${rv}" && ab::semver::lt "${v}" "${maj}.$((min + 1)).0"
    return $?
  fi

  # Wildcard patch: 1.2.x or 1.2.*
  if [[ "${range}" =~ ^([0-9]+)\.([0-9]+)\.[x*]$ ]]; then
    local rmaj="${BASH_REMATCH[1]}" rmin="${BASH_REMATCH[2]}"
    ab::semver::gte "${v}" "${rmaj}.${rmin}.0" &&
      ab::semver::lt "${v}" "${rmaj}.$((rmin + 1)).0"
    return $?
  fi

  # Wildcard minor+patch: 1.x or 1.*
  if [[ "${range}" =~ ^([0-9]+)\.[x*]$ ]]; then
    local rmaj="${BASH_REMATCH[1]}"
    ab::semver::gte "${v}" "${rmaj}.0.0" &&
      ab::semver::lt "${v}" "$((rmaj + 1)).0.0"
    return $?
  fi

  # Comparison operators
  if [[ "${range}" == ">="* ]]; then
    ab::semver::gte "${v}" "$(ab::semver::strip_prefix "${range:2}")"
    return $?
  fi
  if [[ "${range}" == "<="* ]]; then
    ab::semver::lte "${v}" "$(ab::semver::strip_prefix "${range:2}")"
    return $?
  fi
  if [[ "${range}" == ">"* ]]; then
    ab::semver::gt "${v}" "$(ab::semver::strip_prefix "${range:1}")"
    return $?
  fi
  if [[ "${range}" == "<"* ]]; then
    ab::semver::lt "${v}" "$(ab::semver::strip_prefix "${range:1}")"
    return $?
  fi
  if [[ "${range}" == "="* ]]; then
    ab::semver::eq "${v}" "$(ab::semver::strip_prefix "${range:1}")"
    return $?
  fi

  # Plain version: exact match
  ab::semver::eq "${v}" "$(ab::semver::strip_prefix "${range}")"
}

# ---------------------------------------------------------------------------
# Version bumping
# ---------------------------------------------------------------------------
ab::semver::bump_major() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  local maj
  maj="$(ab::semver::major "${v}")"
  printf '%d.0.0\n' "$((maj + 1))"
}

ab::semver::bump_minor() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  local maj min
  maj="$(ab::semver::major "${v}")"
  min="$(ab::semver::minor "${v}")"
  printf '%s.%d.0\n' "${maj}" "$((min + 1))"
}

ab::semver::bump_patch() {
  local v
  v="$(ab::semver::strip_prefix "${1}")"
  local maj min pat
  maj="$(ab::semver::major "${v}")"
  min="$(ab::semver::minor "${v}")"
  pat="$(ab::semver::patch "${v}")"
  printf '%s.%s.%d\n' "${maj}" "${min}" "$((pat + 1))"
}

ab::semver::bump_prerelease() {
  local v="${1}" pre_id="${2:-alpha}"
  local v_stripped
  v_stripped="$(ab::semver::strip_prefix "${v}")"
  local core="${v_stripped%%[+-]*}"
  local current_pre
  current_pre="$(ab::semver::prerelease "${v_stripped}")"

  if [[ -z "${current_pre}" ]]; then
    printf '%s-%s.1\n' "${core}" "${pre_id}"
  else
    # Increment trailing numeric identifier
    if [[ "${current_pre}" =~ ^(.*\.)([0-9]+)$ ]]; then
      printf '%s-%s%d\n' "${core}" "${BASH_REMATCH[1]}" "$((BASH_REMATCH[2] + 1))"
    elif [[ "${current_pre}" =~ ^([0-9]+)$ ]]; then
      printf '%s-%d\n' "${core}" "$((current_pre + 1))"
    else
      printf '%s-%s.1\n' "${core}" "${current_pre}"
    fi
  fi
}

# ---------------------------------------------------------------------------
# ab::semver::sort [--desc] VERSION [VERSION...]
# Sort versions. --desc for descending (newest first). Default: ascending.
# ---------------------------------------------------------------------------
ab::semver::sort() {
  local desc=0 versions=()
  local arg
  for arg in "$@"; do
    [[ "${arg}" == "--desc" ]] && desc=1 || versions+=("${arg}")
  done

  if [[ "${#versions[@]}" -le 1 ]]; then
    printf '%s\n' "${versions[@]:-}"
    return 0
  fi

  # Bubble sort (small lists only; shell is not ideal for large sorts)
  local n="${#versions[@]}" i j tmp
  for ((i = 0; i < n - 1; i++)); do
    for ((j = 0; j < n - i - 1; j++)); do
      local cmp
      cmp="$(ab::semver::compare "${versions[$j]}" "${versions[$((j + 1))]}")"
      if [[ "${desc}" == "1" ]]; then
        [[ "${cmp}" == "-1" ]] && {
          tmp="${versions[$j]}"
          versions[$j]="${versions[$((j + 1))]}"
          versions[$((j + 1))]="${tmp}"
        }
      else
        [[ "${cmp}" == "1" ]] && {
          tmp="${versions[$j]}"
          versions[$j]="${versions[$((j + 1))]}"
          versions[$((j + 1))]="${tmp}"
        }
      fi
    done
  done

  printf '%s\n' "${versions[@]}"
}

# ---------------------------------------------------------------------------
# ab::semver::latest VERSION [VERSION...]
# Print the highest version from a list.
# ---------------------------------------------------------------------------
ab::semver::latest() {
  local sorted
  sorted="$(ab::semver::sort --desc "$@" | head -1)"
  printf '%s' "${sorted}"
}

# ---------------------------------------------------------------------------
# ab::semver::oldest VERSION [VERSION...]
# Print the lowest version from a list.
# ---------------------------------------------------------------------------
ab::semver::oldest() {
  local sorted
  sorted="$(ab::semver::sort "$@" | head -1)"
  printf '%s' "${sorted}"
}
