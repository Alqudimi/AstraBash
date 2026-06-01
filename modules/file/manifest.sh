#!/usr/bin/env bash
# Manifest: file — Filesystem operations module

AB_MODULE_ID="file"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Filesystem: read, write, copy, move, find, lock, backup, watch"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("file" "fs" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::file::read"
  "ab::file::write"
  "ab::file::append"
  "ab::file::copy"
  "ab::file::move"
  "ab::file::delete"
  "ab::file::exists"
  "ab::file::size"
  "ab::file::lines"
  "ab::file::mime_type"
  "ab::file::extension"
  "ab::file::basename"
  "ab::file::dirname"
  "ab::file::absolute"
  "ab::file::is_readable"
  "ab::file::is_writable"
  "ab::file::is_executable"
  "ab::file::mtime"
  "ab::file::checksum"
  "ab::file::temp"
  "ab::file::temp_dir"
  "ab::file::lock"
  "ab::file::unlock"
  "ab::file::backup"
  "ab::file::find"
  "ab::file::glob"
  "ab::file::tree"
  "ab::file::diff"
  "ab::file::tail"
  "ab::file::head"
  "ab::file::grep"
  "ab::file::watch"
)
