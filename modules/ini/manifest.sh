#!/usr/bin/env bash
# Manifest: ini — INI file parser and writer

AB_MODULE_ID="ini"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="INI file parser/writer: get, set, list sections/keys, merge, convert to JSON"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("config" "ini" "parser" "file")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::ini::load"
  "ab::ini::get"
  "ab::ini::set"
  "ab::ini::unset"
  "ab::ini::has"
  "ab::ini::list_sections"
  "ab::ini::list_keys"
  "ab::ini::dump"
  "ab::ini::to_env"
  "ab::ini::save"
  "ab::ini::merge"
  "ab::ini::to_json"
)
