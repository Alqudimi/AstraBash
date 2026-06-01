#!/usr/bin/env bash
# Manifest: url — URL parsing, encoding, and building utilities

AB_MODULE_ID="url"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="URL utilities: encode/decode, parse, build, validate, query string handling"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("url" "http" "network" "encode")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::url::encode"
  "ab::url::decode"
  "ab::url::parse"
  "ab::url::get_scheme"
  "ab::url::get_host"
  "ab::url::get_port"
  "ab::url::get_path"
  "ab::url::get_query"
  "ab::url::get_fragment"
  "ab::url::build"
  "ab::url::validate"
  "ab::url::query_get"
  "ab::url::query_set"
  "ab::url::query_encode"
  "ab::url::join"
)
