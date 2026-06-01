#!/usr/bin/env bash
# Manifest: notify — Cross-platform desktop notifications

AB_MODULE_ID="notify"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Desktop notifications: notify-send, osascript, terminal-notifier — cross-platform"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("notify" "notifications" "system")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::notify::send"
  "ab::notify::info"
  "ab::notify::warn"
  "ab::notify::error"
  "ab::notify::success"
  "ab::notify::available"
  "ab::notify::backend"
)
