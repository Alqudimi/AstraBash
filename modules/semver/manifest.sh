#!/usr/bin/env bash
# Manifest: semver — Semantic versioning module

AB_MODULE_ID="semver"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Semantic versioning: parse, compare, range-check, bump, sort — pure shell"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("semver" "version" "release")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::semver::valid"
  "ab::semver::parse"
  "ab::semver::major"
  "ab::semver::minor"
  "ab::semver::patch"
  "ab::semver::prerelease"
  "ab::semver::build"
  "ab::semver::compare"
  "ab::semver::eq"
  "ab::semver::ne"
  "ab::semver::gt"
  "ab::semver::lt"
  "ab::semver::gte"
  "ab::semver::lte"
  "ab::semver::satisfies"
  "ab::semver::bump_major"
  "ab::semver::bump_minor"
  "ab::semver::bump_patch"
  "ab::semver::bump_prerelease"
  "ab::semver::sort"
  "ab::semver::latest"
  "ab::semver::oldest"
  "ab::semver::strip_prefix"
)
