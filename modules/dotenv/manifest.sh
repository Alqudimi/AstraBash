#!/usr/bin/env bash
# Manifest: dotenv — .env file loader and writer

AB_MODULE_ID="dotenv"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Load/write .env files: export vars, get/set keys, template substitution, validation"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("config" "env" "dotenv" "environment")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::dotenv::load"
  "ab::dotenv::read"
  "ab::dotenv::get"
  "ab::dotenv::set"
  "ab::dotenv::unset"
  "ab::dotenv::has"
  "ab::dotenv::list"
  "ab::dotenv::export_all"
  "ab::dotenv::to_json"
  "ab::dotenv::validate"
  "ab::dotenv::diff"
  "ab::dotenv::template"
)
