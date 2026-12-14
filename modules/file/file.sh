#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: file — Filesystem Operations
# =============================================================================

[[ -n "${_AB_MOD_FILE_LOADED:-}" ]] && return 0
readonly _AB_MOD_FILE_LOADED=1

declare -gA _AB_FILE_LOCKS=()

# ---------------------------------------------------------------------------
# Read / Write
# ---------------------------------------------------------------------------

ab::file::read() {
  local path="$1"
  [[ ! -f "${path}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "${path}"
    return 1
  }
  [[ ! -r "${path}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_READABLE}" "${path}"
    return 1
  }
  cat "${path}"
}

ab::file::write() {
  local path="$1" content="$2"
  local dir
  dir="$(dirname "${path}")"
  [[ -d "${dir}" ]] || mkdir -p "${dir}" || {
    ab::error::throw "${AB_ERR_PERMISSION_DENIED}" "Cannot create dir: ${dir}"
    return 1
  }
  printf '%s' "${content}" >"${path}"
}

ab::file::append() {
  local path="$1" content="$2"
  printf '%s\n' "${content}" >>"${path}"
}

# ---------------------------------------------------------------------------
# Operations
# ---------------------------------------------------------------------------

ab::file::copy() {
  local src="$1" dst="$2" flags="${3:-}"
  [[ ! -f "${src}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "${src}"
    return 1
  }
  mkdir -p "$(dirname "${dst}")" 2>/dev/null
  # flags is an intentional multi-flag word (e.g. "-r"); word splitting
  # into separate arguments is the documented calling contract.
  # shellcheck disable=SC2086
  cp ${flags} "${src}" "${dst}"
}

ab::file::move() {
  local src="$1" dst="$2"
  [[ ! -f "${src}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "${src}"
    return 1
  }
  mkdir -p "$(dirname "${dst}")" 2>/dev/null
  mv "${src}" "${dst}"
}

ab::file::delete() {
  local path="$1"
  # Explicit if: the trailing `[[ -f ]] && rm -f` returned 1 for a missing
  # path — but rm -f semantics are idempotent success, and the rc=1 killed
  # bare callers under set -e (scan_trailing_and 2026-12-15).
  if [[ -f "${path}" ]]; then
    rm -f "${path}"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------

ab::file::exists() { [[ -e "$1" ]]; }
ab::file::is_readable() { [[ -r "$1" ]]; }
ab::file::is_writable() { [[ -w "$1" ]]; }
ab::file::is_executable() { [[ -x "$1" ]]; }

ab::file::size() {
  local path="$1"
  stat -c %s "${path}" 2>/dev/null || stat -f %z "${path}" 2>/dev/null ||
    wc -c <"${path}" | tr -d ' '
}

ab::file::lines() {
  local path="$1"
  [[ ! -f "${path}" ]] && {
    printf '0'
    return
  }
  wc -l <"${path}" | tr -d ' '
}

ab::file::extension() {
  local f="$1" base
  base="$(basename "${f}")"
  [[ "${base}" == *.* ]] && printf '%s' "${base##*.}" || printf ''
}

ab::file::basename() {
  local path="$1" ext="${2:-}"
  if [[ -n "${ext}" ]]; then
    basename "${path}" ".${ext}"
  else
    basename "${path}"
  fi
}

ab::file::dirname() {
  dirname "$1"
}

ab::file::absolute() {
  ab::compat::realpath "$1"
}

ab::file::mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}

ab::file::mime_type() {
  local path="$1"
  if command -v file &>/dev/null; then
    file --mime-type -b "${path}"
  else
    printf 'application/octet-stream'
  fi
}

ab::file::checksum() {
  local path="$1" algo="${2:-sha256}"
  case "${algo}" in
    sha256) sha256sum "${path}" 2>/dev/null | cut -c1-64 ;;
    sha1) sha1sum "${path}" 2>/dev/null | cut -c1-40 ;;
    md5) md5sum "${path}" 2>/dev/null | cut -c1-32 ;;
    *) sha256sum "${path}" 2>/dev/null | cut -c1-64 ;;
  esac
}

# ---------------------------------------------------------------------------
# Temp files
# ---------------------------------------------------------------------------

ab::file::temp() {
  local prefix="${1:-ab_tmp}"
  local suffix="${2:-}"
  if [[ -n "${suffix}" ]]; then
    mktemp "/tmp/${prefix}.XXXXXX.${suffix}"
  else
    mktemp "/tmp/${prefix}.XXXXXX"
  fi
}

ab::file::temp_dir() {
  local prefix="${1:-ab_tmp}"
  mktemp -d "/tmp/${prefix}.XXXXXX"
}

# ---------------------------------------------------------------------------
# File locking
# ---------------------------------------------------------------------------

ab::file::lock() {
  local path="$1" timeout="${2:-10}"
  local lock_file="${path}.lock"
  local elapsed=0

  while [[ -f "${lock_file}" ]] && ((elapsed < timeout)); do
    sleep 0.1 2>/dev/null || sleep 1
    elapsed=$((elapsed + 1))
  done

  if [[ -f "${lock_file}" ]]; then
    ab::error::throw "${AB_ERR_TIMEOUT}" "Could not acquire lock for: ${path}"
    return 1
  fi

  # Record the real current-process PID (BASHPID). '$$' would write the parent
  # shell's PID when called inside a subshell/command substitution.
  printf '%d' "${BASHPID:-${$}}" >"${lock_file}"
  _AB_FILE_LOCKS["${path}"]="${lock_file}"
}

ab::file::unlock() {
  local path="$1"
  local lock_file="${path}.lock"
  rm -f "${lock_file}" 2>/dev/null
  ab::compat::assoc_unset _AB_FILE_LOCKS "${path}"
}

# ---------------------------------------------------------------------------
# Backup
# ---------------------------------------------------------------------------

ab::file::backup() {
  local path="$1"
  local backup_dir="${2:-$(dirname "${path}")}"
  [[ ! -f "${path}" ]] && {
    ab::error::throw "${AB_ERR_FILE_NOT_FOUND}" "${path}"
    return 1
  }
  local ts
  # Defensive rescue: a timestamp read must never abort the caller under
  # set -e, however exotic the environment.
  ts="$(date '+%Y%m%d%H%M%S' 2>/dev/null || printf '')"
  # SC2155 hygiene (2.3.13): declare first, assign second. basename on a
  # verified -f path always exits 0 (proven 2026-12-14); the split keeps
  # that fact observable instead of masked behind `local`.
  local bak
  bak="${backup_dir}/$(basename "${path}").${ts}.bak"
  # Unwritable backup_dir used to abort the caller via mkdir/cp under
  # set -e — fail clean with rc=1 and a typed error instead.
  if ! mkdir -p "${backup_dir}" 2>/dev/null; then
    ab::error::throw "${AB_ERR_FILE_NOT_WRITABLE}" "${backup_dir}"
    return 1
  fi
  if ! cp "${path}" "${bak}" 2>/dev/null; then
    ab::error::throw "${AB_ERR_FILE_NOT_WRITABLE}" "${bak}"
    return 1
  fi
  printf '%s' "${bak}"
}

# ---------------------------------------------------------------------------
# Find / glob
# ---------------------------------------------------------------------------

ab::file::find() {
  local dir="$1" pattern="${2:-*}" max_depth="${3:-}"
  if [[ -n "${max_depth}" ]]; then
    find "${dir}" -maxdepth "${max_depth}" -name "${pattern}" 2>/dev/null
  else
    find "${dir}" -name "${pattern}" 2>/dev/null
  fi
}

ab::file::glob() {
  local pattern="$1"
  local f
  for f in ${pattern}; do
    [[ -e "${f}" ]] && printf '%s\n' "${f}"
  done
}

ab::file::tree() {
  local dir="${1:-.}" prefix="${2:-}"
  local entries=("${dir}"/*)
  local i last_i=$((${#entries[@]} - 1))
  for ((i = 0; i <= ${last_i}; i++)); do
    local entry="${entries[$i]}"
    [[ ! -e "${entry}" ]] && continue
    local connector="├── "
    [[ "${i}" == "${last_i}" ]] && connector="└── "
    local name
    name="$(basename "${entry}")"
    printf '%s%s%s\n' "${prefix}" "${connector}" "${name}"
    if [[ -d "${entry}" ]]; then
      local child_prefix="${prefix}"
      [[ "${i}" == "${last_i}" ]] && child_prefix+="    " || child_prefix+="│   "
      ab::file::tree "${entry}" "${child_prefix}"
    fi
  done
}

ab::file::tail() {
  local path="$1" n="${2:-10}"
  tail -n "${n}" "${path}"
}

ab::file::head() {
  local path="$1" n="${2:-10}"
  head -n "${n}" "${path}"
}

ab::file::grep() {
  local pattern="$1" path="$2" flags="${3:-}"
  # flags is an intentional multi-flag word (e.g. "-i -n"); splitting is
  # the calling contract of ab::file::grep.
  # shellcheck disable=SC2086
  grep ${flags} "${pattern}" "${path}" 2>/dev/null
}

ab::file::diff() {
  local a="$1" b="$2"
  diff "${a}" "${b}" 2>/dev/null
}

ab::file::watch() {
  local path="$1" callback="${2:-}"
  if command -v inotifywait &>/dev/null; then
    while inotifywait -q -e modify,create,delete "${path}" &>/dev/null; do
      [[ -n "${callback}" ]] && "${callback}" "${path}" || true
    done
  elif command -v fswatch &>/dev/null; then
    fswatch -1 "${path}" &>/dev/null
    [[ -n "${callback}" ]] && "${callback}" "${path}" || true
  else
    ab::error::throw "${AB_ERR_CMD_NOT_FOUND}" "No file watcher available (install inotifywait or fswatch)"
    return 1
  fi
}
