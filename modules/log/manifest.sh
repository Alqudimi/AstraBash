#!/usr/bin/env bash
# Manifest: log — Structured logging module

AB_MODULE_ID="log"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Structured logging: levels, file output, audit trail, syslog, trace"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("log" "diagnostics" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::log::debug"
  "ab::log::info"
  "ab::log::warn"
  "ab::log::error"
  "ab::log::fatal"
  "ab::log::set_level"
  "ab::log::get_level"
  "ab::log::set_file"
  "ab::log::set_format"
  "ab::log::enable_color"
  "ab::log::disable_color"
  "ab::log::enable_timestamps"
  "ab::log::disable_timestamps"
  "ab::log::audit"
  "ab::log::trace"
  "ab::log::structured"
  "ab::log::flush"
  "ab::log::rotate"
)
