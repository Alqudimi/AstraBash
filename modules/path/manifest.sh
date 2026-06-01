#!/usr/bin/env bash
# Manifest: path — Path manipulation module

AB_MODULE_ID="path"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Path utilities: join, normalize, resolve, relative, expand — zero external deps"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("path" "filesystem" "string" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::path::join"
  "ab::path::normalize"
  "ab::path::dirname"
  "ab::path::basename"
  "ab::path::extension"
  "ab::path::strip_extension"
  "ab::path::exists"
  "ab::path::is_absolute"
  "ab::path::is_relative"
  "ab::path::expand"
  "ab::path::resolve"
  "ab::path::relative"
  "ab::path::common_prefix"
  "ab::path::is_subpath"
  "ab::path::split"
  "ab::path::depth"
  "ab::path::sanitize"
  "ab::path::with_extension"
  "ab::path::temp"
  "ab::path::temp_dir"
)
