#!/usr/bin/env bash
# Manifest: str — String processing module

AB_MODULE_ID="str"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="String manipulation: trim, case, pad, split, search, templates"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("string" "text" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::str::trim"
  "ab::str::ltrim"
  "ab::str::rtrim"
  "ab::str::upper"
  "ab::str::lower"
  "ab::str::title"
  "ab::str::len"
  "ab::str::contains"
  "ab::str::starts_with"
  "ab::str::ends_with"
  "ab::str::replace"
  "ab::str::replace_all"
  "ab::str::split"
  "ab::str::join"
  "ab::str::pad_left"
  "ab::str::pad_right"
  "ab::str::pad_center"
  "ab::str::repeat"
  "ab::str::reverse"
  "ab::str::substr"
  "ab::str::index_of"
  "ab::str::slug"
  "ab::str::truncate"
  "ab::str::strip_ansi"
  "ab::str::is_empty"
  "ab::str::is_numeric"
  "ab::str::is_alpha"
  "ab::str::template"
  "ab::str::indent"
  "ab::str::dedent"
  "ab::str::count"
  "ab::str::normalize_ws"
)
