#!/usr/bin/env bash
# Manifest: env — Environment variable management module

AB_MODULE_ID="env"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Environment variables: get, set, require, interpolate, snapshot, diff, push/pop"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("env" "environment" "config" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::env::get"
  "ab::env::set"
  "ab::env::has"
  "ab::env::require"
  "ab::env::unset"
  "ab::env::list"
  "ab::env::list_prefix"
  "ab::env::interpolate"
  "ab::env::expand"
  "ab::env::snapshot"
  "ab::env::restore"
  "ab::env::diff"
  "ab::env::push"
  "ab::env::pop"
  "ab::env::from_file"
  "ab::env::to_file"
  "ab::env::assert_vars"
  "ab::env::defaults"
  "ab::env::map_prefix"
  "ab::env::is_truthy"
  "ab::env::is_falsy"
)
