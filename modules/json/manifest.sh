#!/usr/bin/env bash
# Manifest: json — JSON parsing and generation module

AB_MODULE_ID="json"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="JSON: parse, query, generate, validate — auto-selects jq/python/node"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("json" "data" "parsing")
AB_MODULE_CAPABILITIES=("json")
AB_MODULE_EXPORTS=(
  "ab::json::get"
  "ab::json::set"
  "ab::json::delete"
  "ab::json::keys"
  "ab::json::values"
  "ab::json::length"
  "ab::json::has"
  "ab::json::type"
  "ab::json::array_push"
  "ab::json::array_get"
  "ab::json::merge"
  "ab::json::pretty"
  "ab::json::compact"
  "ab::json::validate"
  "ab::json::to_env"
  "ab::json::from_env"
  "ab::json::encode_string"
  "ab::json::query"
)
