#!/usr/bin/env bash
# Manifest: prompt — Interactive user input prompts

AB_MODULE_ID="prompt"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Interactive prompts: text input, confirm, select, password, number, multiselect"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("color")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("ui" "interactive" "input" "prompt")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::prompt::text"
  "ab::prompt::confirm"
  "ab::prompt::select"
  "ab::prompt::multiselect"
  "ab::prompt::password"
  "ab::prompt::number"
  "ab::prompt::date"
  "ab::prompt::file"
  "ab::prompt::set_theme"
)
