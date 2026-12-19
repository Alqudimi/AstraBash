#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: archive — Pack / Unpack / List / Verify
# =============================================================================
# Create and restore tar, tar.gz/tgz and zip archives with checksum-first
# safety rails:
#
#   * ab::archive::pack   builds the archive AND a sha256 sidecar next to it
#   * ab::archive::list   prints member names, one per line
#   * ab::archive::verify re-computes the hash and compares the sidecar
#   * ab::archive::unpack refuses dangerous archives and verifies the sidecar
#     (when present) BEFORE extracting a single byte
#
# External tools (honest dependency contract):
#   - tar            REQUIRED (declared in the manifest; the module refuses to
#                    import without it)
#   - unzip/zip      only needed when you pick the .zip format — tar work
#                    never touches them
#   - sha256 hash    the first available of: sha256sum, shasum -a 256,
#                    openssl dgst -sha256 -r
#
# Security model (defense in depth, verified against GNU tar 1.35):
#   1. Before extraction the member list is scanned and ANY member with a
#      ".." path component aborts the unpack with a loud WARN — this does
#      not rely on the local tar version (old/BusyBox tars may allow it).
#   2. Symlink members whose target is absolute or contains a ".." component
#      also abort the unpack (write-through-symlink "tar slip" guard; GNU tar
#      >= 1.32 refuses the write-through itself, we refuse the archive too).
#   3. A sidecar-mismatched archive is never extracted (checksum first).
#   Scope note: zip member names are guarded against ".." components too;
#   zip symlink targets are NOT parsed (Info-ZIP only restores symlinks for
#   archives created with zip -y — treat untrusted .zip as untrusted input).
#   Backslash names (..\evil) are literal filenames on Linux, not separators.
#
# Error convention (matches config/units house style):
#   rejection = one-line "[archive] WARN: ..." on stderr + return 1
#   success   = quiet, rc=0
# =============================================================================

[[ -n "${_AB_MOD_ARCHIVE_LOADED:-}" ]] && return 0
readonly _AB_MOD_ARCHIVE_LOADED=1

# ---------------------------------------------------------------------------
# Internal: classify ARCHIVE by extension → tar | targz | zip (rc=1 unknown).
# ---------------------------------------------------------------------------
_ab_archive_kind() {
  local low="${1,,}"
  case "${low}" in
    *.tar.gz | *.tgz) printf 'targz' ;;
    *.tar) printf 'tar' ;;
    *.zip) printf 'zip' ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Internal: sha256 hex digest of FILE via the first available tool.
# Prints the hash on stdout, rc=1 when no tool can produce a hash.
# ---------------------------------------------------------------------------
_ab_archive_sha256() {
  local file="$1" h=""
  if command -v sha256sum >/dev/null 2>&1; then
    h="$(sha256sum -- "${file}" 2>/dev/null | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    h="$(shasum -a 256 -- "${file}" 2>/dev/null | awk '{print $1}')"
  elif command -v openssl >/dev/null 2>&1; then
    h="$(openssl dgst -sha256 -r -- "${file}" 2>/dev/null | awk '{print $1}')"
  fi
  [[ -n "${h}" ]] || return 1
  printf '%s' "${h}"
}

# ---------------------------------------------------------------------------
# Internal: member-name check — rc=0 when NAME contains a ".." component.
# ---------------------------------------------------------------------------
_ab_archive_name_is_dangerous() {
  local name="$1" comp
  local -a parts=()
  IFS='/' read -r -a parts <<<"${name}" || true
  for comp in "${parts[@]}"; do
    if [[ "${comp}" == ".." ]]; then
      return 0
    fi
  done
  return 1
}

# ---------------------------------------------------------------------------
# Internal: member listing — one member name per line, rc from the tool.
# ---------------------------------------------------------------------------
_ab_archive_members() {
  local archive="$1" kind="$2"
  if [[ "${kind}" == "zip" ]]; then
    if ! command -v unzip >/dev/null 2>&1; then
      printf '[archive] WARN: zip format needs the unzip command (not found)\n' >&2
      return 1
    fi
    unzip -Z1 "${archive}" 2>/dev/null
  else
    tar -tf "${archive}" 2>/dev/null
  fi
}

# ---------------------------------------------------------------------------
# Internal: rc=0 when the archive holds a symlink member whose target is
# absolute or escapes via ".." (tar slip guard). Parsed from `tar -tvf`
# output — the target is everything after the " -> " separator.
# ---------------------------------------------------------------------------
_ab_archive_symlink_danger() {
  local archive="$1" kind="$2" target comp
  [[ "${kind}" == "zip" ]] && return 1 # zip targets not parsed — see header
  local -a targets=()
  while IFS= read -r line; do
    [[ "${line}" == l* ]] || continue # perms field starts with 'l' = symlink
    target="${line#* -> }"
    [[ "${target}" == "${line}" ]] && continue # no " -> " separator found
    targets+=("${target}")
  done < <(tar -tvf "${archive}" 2>/dev/null)
  local t
  for t in "${targets[@]}"; do
    if [[ "${t}" == /* ]]; then
      return 0
    fi
    local -a parts=()
    IFS='/' read -r -a parts <<<"${t}" || true
    for comp in "${parts[@]}"; do
      if [[ "${comp}" == ".." ]]; then
        return 0
      fi
    done
  done
  return 1
}

# ---------------------------------------------------------------------------
# ab::archive::pack ARCHIVE SRC [SRC...]
# Build ARCHIVE from one or more sources (files and/or directories).
#
# Contract:
#   * ARCHIVE extension selects the format: .tar / .tar.gz / .tgz / .zip
#   * every SRC must exist (checked before anything is created)
#   * refuses to overwrite an existing ARCHIVE — zip would silently UPDATE
#     an existing archive leaving stale entries behind; remove it first
#   * auto-creates the parent directory of ARCHIVE
#   * on success also writes ARCHIVE.sha256 (sha256sum-format sidecar:
#     "<hash>  <basename>") — verify/unpack rely on it
#   * members are stored with the paths as given; tar strips a leading "/"
#     at creation time (its own warning is visible on stderr)
# ---------------------------------------------------------------------------
ab::archive::pack() {
  local archive="${1:-}"
  shift || true
  local -a sources=("${@}")

  if [[ -z "${archive}" ]]; then
    printf '[archive] WARN: pack: ARCHIVE path required\n' >&2
    return 1
  fi
  if (( ${#sources[@]} == 0 )); then
    printf '[archive] WARN: pack: at least one SRC path required\n' >&2
    return 1
  fi
  local kind
  if ! kind="$(_ab_archive_kind "${archive}")"; then
    printf '[archive] WARN: pack: unsupported archive type (use .tar, .tar.gz, .tgz or .zip): %s\n' "${archive}" >&2
    return 1
  fi
  local s
  for s in "${sources[@]}"; do
    if [[ ! -e "${s}" ]]; then
      printf '[archive] WARN: pack: source not found: %s\n' "${s}" >&2
      return 1
    fi
  done
  if [[ "${kind}" == "zip" ]] && ! command -v zip >/dev/null 2>&1; then
    printf '[archive] WARN: pack: zip format needs the zip command (not found)\n' >&2
    return 1
  fi
  if ! command -v sha256sum >/dev/null 2>&1 &&
    ! command -v shasum >/dev/null 2>&1 &&
    ! command -v openssl >/dev/null 2>&1; then
    printf '[archive] WARN: pack: no sha256 tool found (need sha256sum, shasum or openssl)\n' >&2
    return 1
  fi
  if [[ -e "${archive}" ]]; then
    printf '[archive] WARN: pack: target already exists (remove it first): %s\n' "${archive}" >&2
    return 1
  fi

  local dir="${archive%/*}"
  [[ "${dir}" == "${archive}" ]] && dir="."
  if [[ ! -d "${dir}" ]]; then
    mkdir -p -- "${dir}" 2>/dev/null || {
      printf '[archive] WARN: pack: cannot create directory: %s\n' "${dir}" >&2
      return 1
    }
  fi

  local rc=0
  case "${kind}" in
    zip)
      zip -qr "${archive}" "${sources[@]}" || rc=$?
      ;;
    targz)
      tar -czf "${archive}" -- "${sources[@]}" || rc=$?
      ;;
    tar)
      tar -cf "${archive}" -- "${sources[@]}" || rc=$?
      ;;
  esac
  if (( rc != 0 )); then
    rm -f -- "${archive}" # never leave a half-written archive behind
    printf '[archive] WARN: pack: archive creation failed (rc=%d)\n' "${rc}" >&2
    return 1
  fi

  local hash
  if ! hash="$(_ab_archive_sha256 "${archive}")"; then
    printf '[archive] WARN: pack: hash computation failed for %s\n' "${archive}" >&2
    return 1
  fi
  if ! printf '%s  %s\n' "${hash}" "${archive##*/}" >"${archive}.sha256"; then
    printf '[archive] WARN: pack: cannot write sidecar: %s.sha256\n' "${archive}" >&2
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::archive::list ARCHIVE
# Print member names, one per line. rc=1 on missing/unsupported archive,
# rc from the listing tool otherwise.
# ---------------------------------------------------------------------------
ab::archive::list() {
  local archive="${1:-}"
  if [[ -z "${archive}" ]]; then
    printf '[archive] WARN: list: ARCHIVE path required\n' >&2
    return 1
  fi
  if [[ ! -f "${archive}" ]]; then
    printf '[archive] WARN: list: archive not found: %s\n' "${archive}" >&2
    return 1
  fi
  local kind
  if ! kind="$(_ab_archive_kind "${archive}")"; then
    printf '[archive] WARN: list: unsupported archive type (use .tar, .tar.gz, .tgz or .zip): %s\n' "${archive}" >&2
    return 1
  fi

  local out rc=0
  if ! out="$(_ab_archive_members "${archive}" "${kind}")"; then
    rc=$?
  fi
  [[ -n "${out}" ]] && printf '%s\n' "${out}"
  return "${rc}"
}

# ---------------------------------------------------------------------------
# ab::archive::verify ARCHIVE
# Re-compute the sha256 of ARCHIVE and compare it with the first field of
# the ARCHIVE.sha256 sidecar (case-insensitive). Quiet on success (rc=0);
# loud WARN + rc=1 on missing sidecar, unreadable sidecar or mismatch.
# ---------------------------------------------------------------------------
ab::archive::verify() {
  local archive="${1:-}"
  if [[ -z "${archive}" ]]; then
    printf '[archive] WARN: verify: ARCHIVE path required\n' >&2
    return 1
  fi
  if [[ ! -f "${archive}" ]]; then
    printf '[archive] WARN: verify: archive not found: %s\n' "${archive}" >&2
    return 1
  fi

  local sidecar="${archive}.sha256"
  if [[ ! -f "${sidecar}" ]]; then
    printf '[archive] WARN: verify: no sidecar %s (it is written by ab::archive::pack)\n' "${sidecar}" >&2
    return 1
  fi
  local expected=""
  read -r expected _ <"${sidecar}" 2>/dev/null || true
  if [[ -z "${expected}" ]]; then
    printf '[archive] WARN: verify: unreadable sidecar: %s\n' "${sidecar}" >&2
    return 1
  fi
  local actual
  if ! actual="$(_ab_archive_sha256 "${archive}")"; then
    printf '[archive] WARN: verify: cannot hash %s (no sha256 tool?)\n' "${archive}" >&2
    return 1
  fi
  if [[ "${actual,,}" != "${expected,,}" ]]; then
    printf '[archive] WARN: verify: checksum mismatch for %s\n' "${archive}" >&2
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# ab::archive::unpack ARCHIVE [DEST_DIR]
# Extract ARCHIVE into DEST_DIR (default: current directory).
#
# Contract (every guard runs BEFORE anything is written to DEST_DIR):
#   * refuses dangerous archives without creating the destination
#   * dest directory is auto-created only once all guards passed
#   * refuses members whose name has a ".." path component
#   * refuses symlink members whose target is absolute or contains ".."
#     (tar formats; see the header note for zip scope)
#   * when ARCHIVE.sha256 exists it is verified first — a mismatched archive
#     is never extracted; no sidecar → extraction proceeds (documented)
#   * existing files at the destination are overwritten (tar default /
#     unzip -o) — unpack into a fresh directory when that matters
# ---------------------------------------------------------------------------
ab::archive::unpack() {
  local archive="${1:-}" dest="${2:-.}"
  if [[ -z "${archive}" ]]; then
    printf '[archive] WARN: unpack: ARCHIVE path required\n' >&2
    return 1
  fi
  if [[ ! -f "${archive}" ]]; then
    printf '[archive] WARN: unpack: archive not found: %s\n' "${archive}" >&2
    return 1
  fi
  local kind
  if ! kind="$(_ab_archive_kind "${archive}")"; then
    printf '[archive] WARN: unpack: unsupported archive type (use .tar, .tar.gz, .tgz or .zip): %s\n' "${archive}" >&2
    return 1
  fi

  # Guards run before the destination is created — a refused archive
  # leaves the filesystem untouched.

  # Guard 1: no ".." members, ever — independent of the local tar version.
  local m
  while IFS= read -r m; do
    [[ -n "${m}" ]] || continue
    if _ab_archive_name_is_dangerous "${m}"; then
      printf '[archive] WARN: unpack: refusing member with .. path component: %s\n' "${m}" >&2
      return 1
    fi
  done < <(_ab_archive_members "${archive}" "${kind}")

  # Guard 2: no escaping symlink targets.
  if _ab_archive_symlink_danger "${archive}" "${kind}"; then
    printf '[archive] WARN: unpack: refusing symlink member with absolute or .. target\n' >&2
    return 1
  fi

  # Guard 3: sidecar checksum, when the sidecar exists.
  if [[ -f "${archive}.sha256" ]]; then
    if ! ab::archive::verify "${archive}"; then
      printf '[archive] WARN: unpack: checksum verification failed against %s.sha256\n' "${archive}" >&2
      return 1
    fi
  fi

  if [[ ! -d "${dest}" ]]; then
    mkdir -p -- "${dest}" 2>/dev/null || {
      printf '[archive] WARN: unpack: cannot create destination directory: %s\n' "${dest}" >&2
      return 1
    }
  fi

  local rc=0
  case "${kind}" in
    zip)
      if ! command -v unzip >/dev/null 2>&1; then
        printf '[archive] WARN: unpack: zip format needs the unzip command (not found)\n' >&2
        return 1
      fi
      unzip -o "${archive}" -d "${dest}" || rc=$?
      ;;
    targz)
      tar -xzf "${archive}" -C "${dest}" || rc=$?
      ;;
    tar)
      tar -xf "${archive}" -C "${dest}" || rc=$?
      ;;
  esac
  return "${rc}"
}
