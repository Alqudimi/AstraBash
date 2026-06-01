#!/usr/bin/env bash
# Manifest: clipboard — Cross-platform clipboard read/write

AB_MODULE_ID="clipboard"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Cross-platform clipboard: copy, paste, clear — pbcopy/xclip/xsel/wl-copy"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("clipboard" "system" "devtools")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::clipboard::copy"
  "ab::clipboard::paste"
  "ab::clipboard::clear"
  "ab::clipboard::copy_file"
  "ab::clipboard::available"
  "ab::clipboard::backend"
)
