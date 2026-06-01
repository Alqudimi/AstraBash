#!/usr/bin/env bash
# Manifest: spinner — Terminal spinner / progress indicator

AB_MODULE_ID="spinner"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Terminal spinners for async operations: start/stop, styles, labels, nested"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("color")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("ui" "terminal" "spinner" "progress" "interactive")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::spinner::start"
  "ab::spinner::stop"
  "ab::spinner::update"
  "ab::spinner::succeed"
  "ab::spinner::fail"
  "ab::spinner::warn"
  "ab::spinner::is_running"
  "ab::spinner::set_style"
  "ab::spinner::set_color"
  "ab::spinner::run_with"
  "ab::spinner::list_styles"
)
