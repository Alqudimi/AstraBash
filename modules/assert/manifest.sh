#!/usr/bin/env bash
# Manifest: assert — Testing and assertion framework

AB_MODULE_ID="assert"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Testing framework: assertions, test suites, TAP output, coverage hints"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str" "fmt")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("assert" "testing" "tdd" "qa")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::assert::eq"
  "ab::assert::ne"
  "ab::assert::true"
  "ab::assert::false"
  "ab::assert::null"
  "ab::assert::not_null"
  "ab::assert::empty"
  "ab::assert::not_empty"
  "ab::assert::contains"
  "ab::assert::not_contains"
  "ab::assert::matches"
  "ab::assert::not_matches"
  "ab::assert::gt"
  "ab::assert::lt"
  "ab::assert::gte"
  "ab::assert::lte"
  "ab::assert::file_exists"
  "ab::assert::dir_exists"
  "ab::assert::cmd_exists"
  "ab::assert::exits_ok"
  "ab::assert::exits_fail"
  "ab::assert::output_eq"
  "ab::assert::output_contains"
  "ab::assert::suite_begin"
  "ab::assert::suite_end"
  "ab::assert::test"
  "ab::assert::skip"
  "ab::assert::todo"
  "ab::assert::report"
  "ab::assert::tap_report"
  "ab::assert::reset"
  "ab::assert::set_bail"
  "ab::assert::set_verbose"
  "ab::assert::passed"
  "ab::assert::failed"
  "ab::assert::skipped"
)
