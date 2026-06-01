#!/usr/bin/env bash
# Manifest: config — Configuration file parsing and management

AB_MODULE_ID="config"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Config file parsing and management: .env, .ini, key=value, get/set/export/write"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str" "file")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("config" "env" "ini" "settings" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::config::load"
  "ab::config::load_env"
  "ab::config::load_ini"
  "ab::config::load_kv"
  "ab::config::get"
  "ab::config::set"
  "ab::config::has"
  "ab::config::unset"
  "ab::config::keys"
  "ab::config::sections"
  "ab::config::dump"
  "ab::config::export"
  "ab::config::merge"
  "ab::config::clear"
  "ab::config::write_env"
  "ab::config::write_ini"
  "ab::config::from_env"
  "ab::config::count"
)
