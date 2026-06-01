#!/usr/bin/env bash
# Manifest: validate — Input validation module

AB_MODULE_ID="validate"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Input validation: email, URL, IP, UUID, semver, ranges — pure shell regexes"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("validate" "validation" "input" "security")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::validate::is_email"
  "ab::validate::is_url"
  "ab::validate::is_ipv4"
  "ab::validate::is_ipv6"
  "ab::validate::is_cidr"
  "ab::validate::is_port"
  "ab::validate::is_integer"
  "ab::validate::is_positive_integer"
  "ab::validate::is_float"
  "ab::validate::is_alphanumeric"
  "ab::validate::is_alpha"
  "ab::validate::is_numeric"
  "ab::validate::is_hex"
  "ab::validate::is_base64"
  "ab::validate::is_uuid"
  "ab::validate::is_semver"
  "ab::validate::is_date"
  "ab::validate::is_time"
  "ab::validate::is_slug"
  "ab::validate::is_hostname"
  "ab::validate::not_empty"
  "ab::validate::min_len"
  "ab::validate::max_len"
  "ab::validate::exact_len"
  "ab::validate::matches"
  "ab::validate::not_matches"
  "ab::validate::one_of"
  "ab::validate::not_one_of"
  "ab::validate::in_range"
  "ab::validate::is_file"
  "ab::validate::is_dir"
  "ab::validate::is_executable"
  "ab::validate::assert"
  "ab::validate::all"
  "ab::validate::any"
)
