#!/usr/bin/env bash
# Manifest: schema — Data validation and schema enforcement

AB_MODULE_ID="schema"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Define schemas and validate associative arrays, env vars, or raw values"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("validate" "str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("schema" "validation" "type-check" "data")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::schema::new"
  "ab::schema::field"
  "ab::schema::validate"
  "ab::schema::validate_env"
  "ab::schema::errors"
  "ab::schema::is_valid"
  "ab::schema::coerce"
  "ab::schema::destroy"
  "ab::schema::describe"
)
