#!/usr/bin/env bash
# =============================================================================
# AstraBash Module — clipboard v1.0.0
# Cross-platform clipboard read/write
# Backends: pbcopy (macOS), wl-copy (Wayland), xclip/xsel (X11), clip.exe (WSL)
# =============================================================================

[[ -n "${_AB_MOD_CLIPBOARD_LOADED:-}" ]] && return 0
readonly _AB_MOD_CLIPBOARD_LOADED=1

# ---------------------------------------------------------------------------
# Backend detection (lazy, cached in _AB_CLIPBOARD_BACKEND)
# ---------------------------------------------------------------------------
_AB_CLIPBOARD_BACKEND=""

ab::clipboard::_init() {
  [[ -n "${_AB_CLIPBOARD_BACKEND}" ]] && return 0
  if command -v pbcopy &>/dev/null; then
    _AB_CLIPBOARD_BACKEND="pbcopy"
  elif command -v wl-copy &>/dev/null && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    _AB_CLIPBOARD_BACKEND="wl-copy"
  elif command -v xclip &>/dev/null && [[ -n "${DISPLAY:-}" ]]; then
    _AB_CLIPBOARD_BACKEND="xclip"
  elif command -v xsel &>/dev/null && [[ -n "${DISPLAY:-}" ]]; then
    _AB_CLIPBOARD_BACKEND="xsel"
  elif command -v clip.exe &>/dev/null; then
    _AB_CLIPBOARD_BACKEND="clip.exe"
  else
    _AB_CLIPBOARD_BACKEND="none"
  fi
}

# ---------------------------------------------------------------------------
# ab::clipboard::available — returns 0 if a clipboard backend is usable
# ---------------------------------------------------------------------------
ab::clipboard::available() {
  ab::clipboard::_init
  [[ "${_AB_CLIPBOARD_BACKEND}" != "none" ]]
}

# ---------------------------------------------------------------------------
# ab::clipboard::backend — print the active backend name
# ---------------------------------------------------------------------------
ab::clipboard::backend() {
  ab::clipboard::_init
  printf '%s' "${_AB_CLIPBOARD_BACKEND}"
}

# ---------------------------------------------------------------------------
# ab::clipboard::copy [TEXT]
# Copy TEXT to clipboard. If TEXT is omitted, reads from stdin.
# ---------------------------------------------------------------------------
ab::clipboard::copy() {
  ab::clipboard::_init
  local text
  if [[ $# -gt 0 ]]; then
    text="$1"
  else
    text="$(cat)"
  fi

  case "${_AB_CLIPBOARD_BACKEND}" in
    pbcopy) printf '%s' "${text}" | pbcopy ;;
    wl-copy) printf '%s' "${text}" | wl-copy ;;
    xclip) printf '%s' "${text}" | xclip -selection clipboard ;;
    xsel) printf '%s' "${text}" | xsel --clipboard --input ;;
    clip.exe) printf '%s' "${text}" | clip.exe ;;
    none)
      printf '[clipboard] ERROR: no clipboard backend available\n' >&2
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# ab::clipboard::paste — read from clipboard, print to stdout
# ---------------------------------------------------------------------------
ab::clipboard::paste() {
  ab::clipboard::_init
  case "${_AB_CLIPBOARD_BACKEND}" in
    pbcopy) pbpaste ;;
    wl-copy) wl-paste 2>/dev/null ;;
    xclip) xclip -selection clipboard -o 2>/dev/null ;;
    xsel) xsel --clipboard --output 2>/dev/null ;;
    clip.exe) powershell.exe -NoProfile -Command Get-Clipboard 2>/dev/null ;;
    none)
      printf '[clipboard] ERROR: no clipboard backend available\n' >&2
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# ab::clipboard::clear — clear the clipboard
# ---------------------------------------------------------------------------
ab::clipboard::clear() {
  ab::clipboard::copy ""
}

# ---------------------------------------------------------------------------
# ab::clipboard::copy_file PATH — copy contents of a file to clipboard
# ---------------------------------------------------------------------------
ab::clipboard::copy_file() {
  local path="$1"
  if [[ ! -f "${path}" ]]; then
    printf '[clipboard] ERROR: file not found: %s\n' "${path}" >&2
    return 1
  fi
  # "|| printf ''" (2.3.22 set -e hardening): TOCTOU-safe — a file that
  # vanishes between the existence check and the read degrades to an empty
  # copy instead of aborting the caller under set -e.
  local content
  content="$(cat "${path}" 2>/dev/null || printf '')"
  ab::clipboard::copy "${content}"
}
