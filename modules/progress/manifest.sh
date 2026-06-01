#!/usr/bin/env bash
# Manifest: progress — Terminal progress bars

AB_MODULE_ID="progress"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Terminal progress bars: percentage, bytes, ETA, multi-bar, step tracking"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("color" "math")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("ui" "terminal" "progress" "interactive")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::progress::bar"
  "ab::progress::create"
  "ab::progress::update"
  "ab::progress::increment"
  "ab::progress::done"
  "ab::progress::fail"
  "ab::progress::set_width"
  "ab::progress::set_style"
  "ab::progress::set_label"
  "ab::progress::bytes"
  "ab::progress::steps"
  "ab::progress::clear"
)
