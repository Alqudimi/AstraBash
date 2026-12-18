#!/usr/bin/env bash
# =============================================================================
# AstraBash — Install Script
# =============================================================================
# Installs AstraBash into a chosen prefix directory, symlinks the `ab` CLI
# into a PATH-accessible location, and optionally adds shell integration to
# your .bashrc / .zshrc.
#
# Usage:
#   bash install.sh [OPTIONS]
#
# Options:
#   --prefix DIR        Install root (default: ~/.local/share/astrabash)
#   --bin-dir DIR       Where to symlink `ab` (default: ~/.local/bin)
#   --shell bash|zsh    Shell to configure (default: auto-detect)
#   --no-shell-integration  Skip editing .bashrc/.zshrc
#   --no-bin            Skip symlinking the `ab` CLI
#   --uninstall         Remove a previous installation
#   --yes               Non-interactive: assume yes to all prompts
#   --dry-run           Print actions without executing them
#   --help              Show this help and exit
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Constants / defaults
# ---------------------------------------------------------------------------
readonly _SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly _AB_NAME="AstraBash"
readonly _AB_VERSION="2.3.27"
readonly _AB_MIN_BASH=4
readonly _AB_MIN_ZSH=5

readonly _C_RESET="\033[0m"
readonly _C_BOLD="\033[1m"
readonly _C_GREEN="\033[0;32m"
readonly _C_RED="\033[0;31m"
readonly _C_YELLOW="\033[0;33m"
readonly _C_CYAN="\033[1;36m"
readonly _C_GRAY="\033[0;90m"

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
_PREFIX="${HOME}/.local/share/astrabash"
_BIN_DIR="${HOME}/.local/bin"
_SHELL_TARGET=""
_SHELL_INTEGRATION=1
_INSTALL_BIN=1
_UNINSTALL=0
_YES=0
_DRY_RUN=0

_usage() {
  printf '%b%s — Install Script%b\n\n' "${_C_BOLD}" "${_AB_NAME}" "${_C_RESET}"
  printf 'Usage: bash install.sh [OPTIONS]\n\n'
  printf 'Options:\n'
  printf '  --prefix DIR              Install root (default: ~/.local/share/astrabash)\n'
  printf '  --bin-dir DIR             Where to symlink `ab`  (default: ~/.local/bin)\n'
  printf '  --shell bash|zsh          Shell to configure (default: auto-detect)\n'
  printf '  --no-shell-integration    Skip editing .bashrc/.zshrc\n'
  printf '  --no-bin                  Skip symlinking the `ab` CLI\n'
  printf '  --uninstall               Remove a previous installation\n'
  printf '  --yes                     Non-interactive: assume yes to all prompts\n'
  printf '  --dry-run                 Print actions without executing them\n'
  printf '  --help                    Show this help\n'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)
      _PREFIX="$2"
      shift 2
      ;;
    --bin-dir)
      _BIN_DIR="$2"
      shift 2
      ;;
    --shell)
      _SHELL_TARGET="$2"
      shift 2
      ;;
    --no-shell-integration)
      _SHELL_INTEGRATION=0
      shift
      ;;
    --no-bin)
      _INSTALL_BIN=0
      shift
      ;;
    --uninstall)
      _UNINSTALL=1
      shift
      ;;
    --yes | -y)
      _YES=1
      shift
      ;;
    --dry-run)
      _DRY_RUN=1
      shift
      ;;
    --help | -h)
      _usage
      exit 0
      ;;
    *)
      printf '%bUnknown option: %s%b\n' "${_C_RED}" "$1" "${_C_RESET}" >&2
      exit 1
      ;;
  esac
done

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
_info() { printf '  %b→%b %s\n' "${_C_CYAN}" "${_C_RESET}" "$*"; }
_ok() { printf '  %b✔%b  %s\n' "${_C_GREEN}" "${_C_RESET}" "$*"; }
_warn() { printf '  %b⚠%b  %s\n' "${_C_YELLOW}" "${_C_RESET}" "$*" >&2; }
_err() { printf '  %b✖%b  %s\n' "${_C_RED}" "${_C_RESET}" "$*" >&2; }
_hdr() { printf '\n%b── %s ──%b\n' "${_C_BOLD}" "$*" "${_C_RESET}"; }
_dim() { printf '%b%s%b\n' "${_C_GRAY}" "$*" "${_C_RESET}"; }

# Execute or dry-run a command
_run() {
  if [[ "${_DRY_RUN}" -eq 1 ]]; then
    printf '  %b[dry-run]%b %s\n' "${_C_GRAY}" "${_C_RESET}" "$*"
  else
    "$@"
  fi
}

# Ask a yes/no question; returns 0 for yes, 1 for no
_ask() {
  local prompt="$1" default="${2:-y}"
  [[ "${_YES}" -eq 1 ]] && return 0
  printf '  %b%s [Y/n]%b ' "${_C_BOLD}" "${prompt}" "${_C_RESET}"
  local ans
  read -r ans 2>/dev/null || ans="${default}"
  [[ -z "${ans}" || "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
_check_shell_version() {
  local shell_bin="$1"
  case "${shell_bin}" in
    bash)
      local major="${BASH_VERSINFO[0]:-0}"
      if ((major < _AB_MIN_BASH)); then
        _err "Bash ${_AB_MIN_BASH}+ required (found ${BASH_VERSION})"
        return 1
      fi
      ;;
    zsh)
      if ! command -v zsh &>/dev/null; then
        _err "zsh not found in PATH"
        return 1
      fi
      local zsh_ver
      zsh_ver="$(zsh --version 2>/dev/null | awk '{print $2}' | cut -d. -f1)"
      if ((zsh_ver < _AB_MIN_ZSH)); then
        _err "Zsh ${_AB_MIN_ZSH}+ required (found ${zsh_ver})"
        return 1
      fi
      ;;
  esac
  return 0
}

_detect_shell() {
  if [[ -n "${_SHELL_TARGET}" ]]; then
    echo "${_SHELL_TARGET}"
    return
  fi
  local current_shell
  current_shell="$(basename "${SHELL:-bash}")"
  case "${current_shell}" in
    bash | zsh) echo "${current_shell}" ;;
    *) echo "bash" ;;
  esac
}

_shell_rc_file() {
  local shell_name="$1"
  case "${shell_name}" in
    bash)
      if [[ -f "${HOME}/.bashrc" ]]; then
        echo "${HOME}/.bashrc"
      elif [[ -f "${HOME}/.bash_profile" ]]; then
        echo "${HOME}/.bash_profile"
      else
        echo "${HOME}/.bashrc"
      fi
      ;;
    zsh) echo "${HOME}/.zshrc" ;;
    *) echo "${HOME}/.bashrc" ;;
  esac
}

# ---------------------------------------------------------------------------
# Source validation: is this a real AstraBash repo?
# ---------------------------------------------------------------------------
_validate_source() {
  local src="$1"
  [[ -f "${src}/astrabash.sh" ]] || {
    _err "Missing: ${src}/astrabash.sh"
    return 1
  }
  [[ -f "${src}/bin/ab" ]] || {
    _err "Missing: ${src}/bin/ab"
    return 1
  }
  [[ -d "${src}/runtime" ]] || {
    _err "Missing: ${src}/runtime/"
    return 1
  }
  [[ -d "${src}/modules" ]] || {
    _err "Missing: ${src}/modules/"
    return 1
  }
  return 0
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
_do_uninstall() {
  _hdr "Uninstalling ${_AB_NAME}"

  local ab_link="${_BIN_DIR}/ab"
  local rc_marker_bash='# AstraBash shell integration'
  local rc_marker_zsh='# AstraBash shell integration'

  # Remove symlink
  if [[ -L "${ab_link}" ]]; then
    _info "Removing symlink: ${ab_link}"
    _run rm -f "${ab_link}"
    _ok "Removed: ${ab_link}"
  else
    _warn "Symlink not found: ${ab_link}"
  fi

  # Remove shell integration lines
  for rc in "${HOME}/.bashrc" "${HOME}/.bash_profile" "${HOME}/.zshrc"; do
    if [[ -f "${rc}" ]] && grep -q 'AstraBash shell integration' "${rc}" 2>/dev/null; then
      _info "Removing shell integration from ${rc}"
      if [[ "${_DRY_RUN}" -eq 0 ]]; then
        local tmp
        tmp="$(mktemp)"
        # Remove the block between the AstraBash markers
        sed '/# AstraBash shell integration/,/# end AstraBash/d' "${rc}" >"${tmp}"
        cp "${tmp}" "${rc}"
        rm -f "${tmp}"
      else
        printf '  %b[dry-run]%b would edit: %s\n' "${_C_GRAY}" "${_C_RESET}" "${rc}"
      fi
      _ok "Cleaned: ${rc}"
    fi
  done

  # Remove install directory
  if [[ -d "${_PREFIX}" ]]; then
    _info "Removing install directory: ${_PREFIX}"
    if _ask "Delete ${_PREFIX} and all its contents?"; then
      _run rm -rf "${_PREFIX}"
      _ok "Removed: ${_PREFIX}"
    else
      _warn "Skipped deletion of ${_PREFIX}"
    fi
  else
    _warn "Install directory not found: ${_PREFIX}"
  fi

  printf '\n'
  _ok "${_AB_NAME} uninstalled."
  printf '\n'
}

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------
_do_install() {
  local src="${_SCRIPT_DIR}"
  local shell_name
  shell_name="$(_detect_shell)"

  _hdr "Installing ${_AB_NAME} v${_AB_VERSION}"
  _dim "  Source : ${src}"
  _dim "  Target : ${_PREFIX}"
  _dim "  Shell  : ${shell_name}"
  [[ "${_INSTALL_BIN}" -eq 1 ]] && _dim "  bin/ab : ${_BIN_DIR}/ab"
  [[ "${_SHELL_INTEGRATION}" -eq 1 ]] && _dim "  RC file: $(_shell_rc_file "${shell_name}")"
  [[ "${_DRY_RUN}" -eq 1 ]] && _dim "  Mode   : DRY RUN — no changes will be made"
  printf '\n'

  # ── Pre-flight ────────────────────────────────────────────────────────────
  _hdr "Pre-flight checks"

  _info "Validating source tree"
  _validate_source "${src}" || exit 1
  _ok "Source tree valid"

  _info "Checking shell version"
  _check_shell_version "${shell_name}" || exit 1
  _ok "Shell OK: ${shell_name} ${BASH_VERSION:-}"

  _info "Checking for bash 4.0+"
  if ((BASH_VERSINFO[0] < 4)); then
    _err "Bash 4.0+ required to run the installer itself"
    exit 1
  fi
  _ok "Installer shell OK"

  # ── Confirm ───────────────────────────────────────────────────────────────
  if ! _ask "Proceed with installation?"; then
    printf '\nInstallation cancelled.\n'
    exit 0
  fi

  # ── Copy files ────────────────────────────────────────────────────────────
  _hdr "Copying files"

  # Create directory structure
  _info "Creating: ${_PREFIX}"
  _run mkdir -p \
    "${_PREFIX}" \
    "${_PREFIX}/runtime" \
    "${_PREFIX}/modules" \
    "${_PREFIX}/plugins" \
    "${_PREFIX}/generated" \
    "${_PREFIX}/completions/bash" \
    "${_PREFIX}/completions/zsh" \
    "${_PREFIX}/bin"

  # Core entry point
  _info "Installing: astrabash.sh"
  _run cp -f "${src}/astrabash.sh" "${_PREFIX}/astrabash.sh"

  # Runtime subsystems
  _info "Installing: runtime/"
  _run cp -rf "${src}/runtime/." "${_PREFIX}/runtime/"

  # Modules
  _info "Installing: modules/"
  _run cp -rf "${src}/modules/." "${_PREFIX}/modules/"

  # Plugins directory (copy if non-empty)
  if [[ -d "${src}/plugins" ]] && [[ -n "$(ls -A "${src}/plugins" 2>/dev/null)" ]]; then
    _info "Installing: plugins/"
    _run cp -rf "${src}/plugins/." "${_PREFIX}/plugins/"
  fi

  # Generated assets
  if [[ -d "${src}/generated" ]]; then
    _info "Installing: generated/"
    _run cp -rf "${src}/generated/." "${_PREFIX}/generated/"
  fi

  # CLI
  _info "Installing: bin/ab"
  _run cp -f "${src}/bin/ab" "${_PREFIX}/bin/ab"
  _run chmod +x "${_PREFIX}/bin/ab"

  # Shell completions (bash + zsh) — skipped gracefully on source trees
  # that predate the completions/ directory.
  if [[ -f "${src}/completions/bash/ab.bash" && -f "${src}/completions/zsh/_ab" ]]; then
    _info "Installing: completions/"
    _run cp -f "${src}/completions/bash/ab.bash" "${_PREFIX}/completions/bash/ab.bash"
    _run cp -f "${src}/completions/zsh/_ab" "${_PREFIX}/completions/zsh/_ab"
  else
    _warn "completions/ not found in source — skipping (older source tree?)"
  fi

  _ok "Files installed to: ${_PREFIX}"

  # ── Re-generate autoload map ───────────────────────────────────────────────
  _hdr "Generating autoload map"
  _info "Running: ab generate"
  if [[ "${_DRY_RUN}" -eq 0 ]]; then
    if AB_ROOT_DIR="${_PREFIX}" bash "${_PREFIX}/bin/ab" generate 2>/dev/null; then
      _ok "Autoload map generated"
    else
      _warn "Could not generate autoload map (non-fatal — will scan on first boot)"
    fi
  else
    printf '  %b[dry-run]%b would run: ab generate\n' "${_C_GRAY}" "${_C_RESET}"
  fi

  # ── Symlink bin/ab ────────────────────────────────────────────────────────
  if [[ "${_INSTALL_BIN}" -eq 1 ]]; then
    _hdr "Installing CLI (ab)"
    _run mkdir -p "${_BIN_DIR}"
    local ab_link="${_BIN_DIR}/ab"
    if [[ -e "${ab_link}" && ! -L "${ab_link}" ]]; then
      _warn "${ab_link} already exists and is not a symlink — skipping"
    else
      _info "Symlinking: ${ab_link} → ${_PREFIX}/bin/ab"
      _run ln -sf "${_PREFIX}/bin/ab" "${ab_link}"
      _ok "CLI available: ${ab_link}"
    fi

    # PATH notice
    if [[ ":${PATH}:" != *":${_BIN_DIR}:"* ]]; then
      _warn "${_BIN_DIR} is not in your PATH"
      _warn "Add this line to your shell RC file:"
      printf '    export PATH="%s:$PATH"\n' "${_BIN_DIR}"
    fi
  fi

  # ── Shell integration ──────────────────────────────────────────────────────
  if [[ "${_SHELL_INTEGRATION}" -eq 1 ]]; then
    _hdr "Shell integration (${shell_name})"
    local rc_file
    rc_file="$(_shell_rc_file "${shell_name}")"
    local marker='# AstraBash shell integration'

    if grep -q "${marker}" "${rc_file}" 2>/dev/null; then
      _warn "Shell integration already present in ${rc_file} — skipping"
      _warn "To update, run: bash install.sh --uninstall && bash install.sh"
    else
      _info "Adding integration to: ${rc_file}"
      local block
      block="$(
        cat <<SHELL_BLOCK

# AstraBash shell integration — added by install.sh
# Remove this block to disable AstraBash (or run: bash ${_PREFIX}/install.sh --uninstall)
export AB_ROOT_DIR="${_PREFIX}"
export AB_BOOT_MODE="\${AB_BOOT_MODE:-fast}"
export AB_PLUGINS_ENABLED="\${AB_PLUGINS_ENABLED:-1}"
# Source AstraBash (lazy — only loads if the shell is interactive)
if [[ -f "\${AB_ROOT_DIR}/astrabash.sh" && \$- == *i* ]]; then
  source "\${AB_ROOT_DIR}/astrabash.sh"
fi
# end AstraBash
SHELL_BLOCK
      )"
      if [[ "${_DRY_RUN}" -eq 0 ]]; then
        touch "${rc_file}"
        printf '%s\n' "${block}" >>"${rc_file}"
        _ok "Shell integration added to: ${rc_file}"
      else
        printf '  %b[dry-run]%b would append to: %s\n' "${_C_GRAY}" "${_C_RESET}" "${rc_file}"
        printf '%b%s%b\n' "${_C_GRAY}" "${block}" "${_C_RESET}"
      fi
    fi
  fi

  # ── Verify installation ────────────────────────────────────────────────────
  _hdr "Verifying installation"
  local verify_ok=1

  if [[ "${_DRY_RUN}" -eq 1 ]]; then
    printf '  %b[dry-run]%b skipping live checks — no files were copied\n' \
      "${_C_GRAY}" "${_C_RESET}"
    _ok "Source tree pre-validated (astrabash.sh, runtime/, modules/, bin/ab all present)"
  else
    _info "Checking astrabash.sh..."
    if [[ -f "${_PREFIX}/astrabash.sh" ]]; then
      _ok "astrabash.sh present"
    else
      _err "astrabash.sh missing!"
      verify_ok=0
    fi

    _info "Checking runtime boot..."
    local boot_out
    if boot_out="$(AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 \
      bash -c "source '${_PREFIX}/astrabash.sh'; echo ok" 2>/dev/null)"; then
      if [[ "${boot_out}" == "ok" ]]; then
        _ok "Runtime boots successfully"
      else
        _warn "Boot output unexpected: ${boot_out}"
      fi
    else
      _err "Runtime failed to boot"
      verify_ok=0
    fi

    _info "Checking ab CLI..."
    if [[ -x "${_PREFIX}/bin/ab" ]]; then
      local ver_out
      ver_out="$(AB_ROOT_DIR="${_PREFIX}" bash "${_PREFIX}/bin/ab" version 2>/dev/null || echo "")"
      if [[ -n "${ver_out}" ]]; then
        _ok "ab CLI: ${ver_out}"
      else
        _warn "ab CLI returned no output"
      fi
    else
      _err "ab CLI not executable"
      verify_ok=0
    fi

    _info "Checking module registry..."
    local mod_count
    mod_count="$(AB_BOOT_MODE=fast AB_PLUGINS_ENABLED=0 bash -c "
      source '${_PREFIX}/astrabash.sh'
      ab::registry::list_modules | wc -w | tr -d ' '
    " 2>/dev/null || echo 0)"
    if ((mod_count >= 20)); then
      _ok "Module registry: ${mod_count} modules registered"
    else
      _warn "Module registry: only ${mod_count} modules found (expected ≥20)"
    fi
  fi

  # ── Summary ───────────────────────────────────────────────────────────────
  printf '\n'
  if [[ "${verify_ok}" -eq 1 ]]; then
    printf '%b╔══════════════════════════════════════════════════════╗%b\n' "${_C_GREEN}" "${_C_RESET}"
    printf '%b║  ✔  %s v%s installed successfully!%b\n' "${_C_GREEN}" "${_AB_NAME}" "${_AB_VERSION}" "${_C_RESET}"
    printf '%b╚══════════════════════════════════════════════════════╝%b\n\n' "${_C_GREEN}" "${_C_RESET}"
  else
    printf '%b╔══════════════════════════════════════════════════════╗%b\n' "${_C_RED}" "${_C_RESET}"
    printf '%b║  ✖  Installation completed with errors               ║%b\n' "${_C_RED}" "${_C_RESET}"
    printf '%b╚══════════════════════════════════════════════════════╝%b\n\n' "${_C_RED}" "${_C_RESET}"
  fi

  printf '%bNext steps:%b\n' "${_C_BOLD}" "${_C_RESET}"
  if [[ "${_SHELL_INTEGRATION}" -eq 1 ]]; then
    local rc_file
    rc_file="$(_shell_rc_file "$(_detect_shell)")"
    printf '  1. Reload your shell:   %bsource %s%b\n' "${_C_CYAN}" "${rc_file}" "${_C_RESET}"
    printf '  2. Verify installation: %bab doctor%b\n' "${_C_CYAN}" "${_C_RESET}"
    printf '  3. Import a module:     %bab::import str%b\n' "${_C_CYAN}" "${_C_RESET}"
  else
    printf '  1. Source manually:     %bsource %s/astrabash.sh%b\n' "${_C_CYAN}" "${_PREFIX}" "${_C_RESET}"
    printf '  2. Verify:              %bab::doctor%b\n' "${_C_CYAN}" "${_C_RESET}"
  fi
  printf '\n'
  printf '%bShell completions (optional):%b\n' "${_C_BOLD}" "${_C_RESET}"
  printf '  bash: add to ~/.bashrc      source %s/completions/bash/ab.bash\n' "${_PREFIX}"
  printf '  zsh:  add to ~/.zshrc       fpath=(%s/completions/zsh $fpath)\n' "${_PREFIX}"
  printf '                               autoload -Uz compinit && compinit\n'
  printf '\n'

  [[ "${verify_ok}" -eq 1 ]] || exit 1
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
_banner() {
  printf '\n%b' "${_C_BOLD}"
  printf '  ░█████╗░░██████╗████████╗██████╗░░█████╗░  \n'
  printf '  ██╔══██╗██╔════╝╚══██╔══╝██╔══██╗██╔══██╗  \n'
  printf '  ███████║╚█████╗░   ██║   ██████╔╝███████║  \n'
  printf '  ██╔══██║░╚═══██╗   ██║   ██╔══██╗██╔══██║  \n'
  printf '  ██║  ██║██████╔╝   ██║   ██║  ██║██║  ██║  \n'
  printf '  ╚═╝  ╚═╝╚═════╝    ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝  \n'
  printf '%b' "${_C_RESET}"
  printf '%b  %s v%s — Production Shell Runtime Framework%b\n\n' \
    "${_C_CYAN}" "${_AB_NAME}" "${_AB_VERSION}" "${_C_RESET}"
}

_banner

if [[ "${_UNINSTALL}" -eq 1 ]]; then
  _do_uninstall
else
  _do_install
fi
