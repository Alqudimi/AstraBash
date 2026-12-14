#!/usr/bin/env bash
# =============================================================================
# AstraBash Runtime — Manifest Parser
# =============================================================================
# Every module ships a manifest.sh file that declares metadata as shell
# variable assignments. The manifest parser sources the file in a clean
# subcontext and validates required fields.
#
# Manifest schema (all variables are module-local):
#
#   AB_MODULE_ID="str"               # unique identifier  (required)
#   AB_MODULE_VERSION="1.0.0"        # semver string       (required)
#   AB_MODULE_DESCRIPTION="..."      # one-line summary    (required)
#   AB_MODULE_DEPS=()                # array of module IDs (optional)
#   AB_MODULE_EXPORTS=()             # exported func names (required)
#   AB_MODULE_REQUIRES=()            # required binaries   (optional)
#   AB_MODULE_COMPAT=("bash4" "zsh") # shell compat flags  (optional)
#   AB_MODULE_LAZY=1                 # 1 = autoload only   (optional, default 1)
#   AB_MODULE_TAGS=()                # categorization tags (optional)
#   AB_MODULE_AUTHOR=""              # author name         (optional)
#   AB_MODULE_HOOKS=()               # lifecycle hooks     (optional)
#   AB_MODULE_CAPABILITIES=()        # required caps       (optional)
#   AB_MODULE_OPTIONAL_DEPS=()       # soft dependencies   (optional)
# =============================================================================

[[ -n "${_AB_MANIFEST_LOADED:-}" ]] && return 0
readonly _AB_MANIFEST_LOADED=1

source "${AB_RUNTIME_DIR}/compat.sh"
source "${AB_RUNTIME_DIR}/registry.sh"
source "${AB_RUNTIME_DIR}/error.sh"

# ---------------------------------------------------------------------------
# Parse a manifest file and load it into the registry
# Usage: ab::manifest::load MODULE_DIR
# ---------------------------------------------------------------------------
ab::manifest::load() {
  local module_dir="$1"
  local manifest_path="${module_dir}/manifest.sh"

  if [[ ! -f "${manifest_path}" ]]; then
    ab::error::throw "${AB_ERR_MANIFEST_INVALID}" \
      "Manifest not found: ${manifest_path}"
    return 1
  fi

  # Read manifest into local variables via sourcing in a subshell, then
  # capture output as KEY=VALUE pairs to avoid polluting current env.
  local manifest_output
  manifest_output="$(
    unset AB_MODULE_ID AB_MODULE_VERSION AB_MODULE_DESCRIPTION \
      AB_MODULE_DEPS AB_MODULE_EXPORTS AB_MODULE_REQUIRES \
      AB_MODULE_COMPAT AB_MODULE_LAZY AB_MODULE_TAGS \
      AB_MODULE_AUTHOR AB_MODULE_HOOKS AB_MODULE_CAPABILITIES \
      AB_MODULE_OPTIONAL_DEPS 2>/dev/null

    AB_MODULE_LAZY=1
    AB_MODULE_DEPS=()
    AB_MODULE_EXPORTS=()
    AB_MODULE_REQUIRES=()
    AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
    AB_MODULE_TAGS=()
    AB_MODULE_HOOKS=()
    AB_MODULE_CAPABILITIES=()
    AB_MODULE_OPTIONAL_DEPS=()

    # shellcheck source=/dev/null
    source "${manifest_path}" 2>/dev/null || exit 1

    # Emit structured output
    printf 'ID=%s\n' "${AB_MODULE_ID:-}"
    printf 'VERSION=%s\n' "${AB_MODULE_VERSION:-}"
    printf 'DESCRIPTION=%s\n' "${AB_MODULE_DESCRIPTION:-}"
    printf 'LAZY=%s\n' "${AB_MODULE_LAZY:-1}"
    printf 'AUTHOR=%s\n' "${AB_MODULE_AUTHOR:-}"

    # Array fields serialized as space-separated
    printf 'DEPS=%s\n' "${AB_MODULE_DEPS[*]:-}"
    printf 'EXPORTS=%s\n' "${AB_MODULE_EXPORTS[*]:-}"
    printf 'REQUIRES=%s\n' "${AB_MODULE_REQUIRES[*]:-}"
    printf 'COMPAT=%s\n' "${AB_MODULE_COMPAT[*]:-}"
    printf 'TAGS=%s\n' "${AB_MODULE_TAGS[*]:-}"
    printf 'HOOKS=%s\n' "${AB_MODULE_HOOKS[*]:-}"
    printf 'CAPABILITIES=%s\n' "${AB_MODULE_CAPABILITIES[*]:-}"
    printf 'OPTIONAL_DEPS=%s\n' "${AB_MODULE_OPTIONAL_DEPS[*]:-}"
  )" || {
    ab::error::throw "${AB_ERR_MANIFEST_INVALID}" \
      "Failed to source manifest: ${manifest_path}"
    return 1
  }

  # Parse captured output into local vars
  local id="" version="" description="" lazy="1" author=""
  local deps="" exports="" requires="" compat="" tags=""
  local hooks="" capabilities="" optional_deps=""

  local line key val
  while IFS= read -r line; do
    key="${line%%=*}"
    val="${line#*=}"
    case "${key}" in
      ID) id="${val}" ;;
      VERSION) version="${val}" ;;
      DESCRIPTION) description="${val}" ;;
      LAZY) lazy="${val}" ;;
      AUTHOR) author="${val}" ;;
      DEPS) deps="${val}" ;;
      EXPORTS) exports="${val}" ;;
      REQUIRES) requires="${val}" ;;
      COMPAT) compat="${val}" ;;
      TAGS) tags="${val}" ;;
      HOOKS) hooks="${val}" ;;
      CAPABILITIES) capabilities="${val}" ;;
      OPTIONAL_DEPS) optional_deps="${val}" ;;
    esac
  done <<<"${manifest_output}"

  # Validate required fields
  if [[ -z "${id}" ]]; then
    ab::error::throw "${AB_ERR_MANIFEST_INVALID}" \
      "Manifest missing AB_MODULE_ID: ${manifest_path}"
    return 1
  fi
  if [[ -z "${version}" ]]; then
    ab::error::throw "${AB_ERR_MANIFEST_INVALID}" \
      "Manifest missing AB_MODULE_VERSION for module '${id}': ${manifest_path}"
    return 1
  fi
  if [[ -z "${exports}" ]]; then
    ab::error::throw "${AB_ERR_MANIFEST_INVALID}" \
      "Manifest missing AB_MODULE_EXPORTS for module '${id}': ${manifest_path}"
    return 1
  fi

  # Register module
  ab::registry::register_module "${id}" "${module_dir}"
  # deps/exports are space-separated lists; word splitting into separate
  # arguments is the intended API contract.
  # shellcheck disable=SC2086
  ab::registry::set_deps "${id}" ${deps}
  # See above; same intended splitting for exports.
  # shellcheck disable=SC2086
  ab::registry::set_exports "${id}" ${exports}

  # Store metadata
  ab::registry::set_meta "${id}" "version" "${version}"
  ab::registry::set_meta "${id}" "description" "${description}"
  ab::registry::set_meta "${id}" "lazy" "${lazy}"
  ab::registry::set_meta "${id}" "author" "${author}"
  ab::registry::set_meta "${id}" "requires" "${requires}"
  ab::registry::set_meta "${id}" "compat" "${compat}"
  ab::registry::set_meta "${id}" "tags" "${tags}"
  ab::registry::set_meta "${id}" "hooks" "${hooks}"
  ab::registry::set_meta "${id}" "capabilities" "${capabilities}"
  ab::registry::set_meta "${id}" "optional_deps" "${optional_deps}"

  return 0
}

# ---------------------------------------------------------------------------
# Scan a directory tree for modules and load all their manifests
# Usage: ab::manifest::scan_dir SCAN_ROOT
# ---------------------------------------------------------------------------
ab::manifest::scan_dir() {
  local scan_root="$1"
  [[ -d "${scan_root}" ]] || return 1

  local manifest_file
  local count=0 failed=0

  while IFS= read -r -d '' manifest_file; do
    local dir
    dir="$(dirname "${manifest_file}")"
    if ab::manifest::load "${dir}"; then
      ((count++))
    else
      ((failed++))
    fi
  done < <(find "${scan_root}" -maxdepth 2 -name "manifest.sh" -print0 2>/dev/null)

  printf '[manifest] Scanned: %d loaded, %d failed\n' "${count}" "${failed}" >&2
  return 0
}

# ---------------------------------------------------------------------------
# Validate manifest without registering (for build/lint purposes)
# Returns 0 if valid, 1 otherwise; prints errors to stderr
# ---------------------------------------------------------------------------
ab::manifest::validate() {
  local manifest_path="$1"
  local errors=0

  [[ -f "${manifest_path}" ]] || {
    printf '[manifest] ERROR: file not found: %s\n' "${manifest_path}" >&2
    return 1
  }

  # Source and validate
  (
    source "${manifest_path}" 2>/dev/null
    [[ -z "${AB_MODULE_ID:-}" ]] && {
      printf 'MISSING: AB_MODULE_ID\n' >&2
      exit 1
    }
    [[ -z "${AB_MODULE_VERSION:-}" ]] && {
      printf 'MISSING: AB_MODULE_VERSION\n' >&2
      exit 1
    }
    [[ ${#AB_MODULE_EXPORTS[@]} -eq 0 ]] && {
      printf 'MISSING: AB_MODULE_EXPORTS\n' >&2
      exit 1
    }
    exit 0
  ) || {
    printf '[manifest] INVALID: %s\n' "${manifest_path}" >&2
    return 1
  }

  return 0
}

# ---------------------------------------------------------------------------
# Register a module from pre-parsed cache data (ultra boot mode).
# Called by _ab_kernel_load_manifests_cache — no subshell needed.
# Format v2: ID|VERSION|LAZY|DEPS|REQUIRES|TAGS|EXPORTS|DIR  (8 fields)
# Format v1: ID|VERSION|LAZY|DEPS|REQUIRES|TAGS|DIR          (7 fields, no exports)
# Usage: ab::manifest::register_from_cache ID VERSION LAZY DEPS REQUIRES TAGS [EXPORTS] DIR
# ---------------------------------------------------------------------------
ab::manifest::register_from_cache() {
  local id="$1" version="$2" lazy="${3:-1}" deps="${4:-}" requires="${5:-}" tags="${6:-}"
  local exports="" dir=""

  # Support both 7-field (legacy) and 8-field (v2, with exports) formats
  if [[ $# -ge 8 ]]; then
    exports="$7"
    dir="$8"
  else
    dir="${7:-}"
  fi

  [[ -z "${id}" || -z "${dir}" ]] && return 1

  # Cache entries written since 2.3.14 store repo-relative dirs (same
  # convention as index.sh) so the cache bytes are machine-independent.
  # Resolve them against AB_ROOT_DIR; absolute entries from caches built
  # before 2.3.14 keep working untouched.
  if [[ "${dir}" != /* && -n "${AB_ROOT_DIR:-}" ]]; then
    dir="${AB_ROOT_DIR}/${dir}"
  fi

  ab::registry::register_module "${id}" "${dir}"
  ab::registry::set_meta "${id}" "version" "${version}"
  ab::registry::set_meta "${id}" "lazy" "${lazy}"
  ab::registry::set_meta "${id}" "requires" "${requires}"
  ab::registry::set_meta "${id}" "tags" "${tags}"

  if [[ -n "${deps}" ]]; then
    # shellcheck disable=SC2086
    ab::registry::set_deps "${id}" ${deps}
  fi

  if [[ -n "${exports}" ]]; then
    # shellcheck disable=SC2086
    ab::registry::set_exports "${id}" ${exports}
  fi

  return 0
}

# ---------------------------------------------------------------------------
# Render a manifest as a human-readable summary
# ---------------------------------------------------------------------------
ab::manifest::show() {
  local id="$1"
  if ! ab::registry::is_registered "${id}"; then
    printf '[manifest] Module not registered: %s\n' "${id}" >&2
    return 1
  fi

  local ver desc lazy author requires tags
  ver="$(ab::registry::get_meta "${id}" "version")"
  desc="$(ab::registry::get_meta "${id}" "description")"
  lazy="$(ab::registry::get_meta "${id}" "lazy")"
  author="$(ab::registry::get_meta "${id}" "author")"
  requires="$(ab::registry::get_meta "${id}" "requires")"
  tags="$(ab::registry::get_meta "${id}" "tags")"
  local path
  path="$(ab::registry::module_path "${id}")"
  local exports
  exports="$(ab::registry::get_exports "${id}")"
  local deps
  deps="$(ab::registry::get_deps "${id}")"

  printf '\n\033[1;36m╭── Module: %s ──\033[0m\n' "${id}"
  printf '\033[0;37m  Version:     \033[0m%s\n' "${ver}"
  printf '\033[0;37m  Description: \033[0m%s\n' "${desc}"
  printf '\033[0;37m  Path:        \033[0m%s\n' "${path}"
  printf '\033[0;37m  Author:      \033[0m%s\n' "${author:-unspecified}"
  printf '\033[0;37m  Lazy:        \033[0m%s\n' "${lazy}"
  printf '\033[0;37m  Tags:        \033[0m%s\n' "${tags:-none}"
  printf '\033[0;37m  Requires:    \033[0m%s\n' "${requires:-none}"
  printf '\033[0;37m  Deps:        \033[0m%s\n' "${deps:-none}"
  printf '\033[0;37m  Loaded:      \033[0m%s\n' "$(ab::registry::is_loaded "${id}" && echo "yes" || echo "no")"
  printf '\033[1;33m  Exports:\033[0m\n'
  local fn
  for fn in ${exports}; do
    printf '    - %s\n' "${fn}"
  done
  printf '\033[1;36m╰────────────────────────────────────────\033[0m\n\n'
}
