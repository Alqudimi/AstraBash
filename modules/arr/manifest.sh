#!/usr/bin/env bash
# Manifest: arr — Array manipulation module

AB_MODULE_ID="arr"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Array operations: sort, search, filter, map, reduce, set ops, assoc arrays"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("array" "data" "collections")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::arr::contains"
  "ab::arr::index_of"
  "ab::arr::push"
  "ab::arr::pop"
  "ab::arr::shift"
  "ab::arr::unshift"
  "ab::arr::slice"
  "ab::arr::splice"
  "ab::arr::join"
  "ab::arr::split"
  "ab::arr::sort"
  "ab::arr::sort_desc"
  "ab::arr::sort_by"
  "ab::arr::reverse"
  "ab::arr::unique"
  "ab::arr::flatten"
  "ab::arr::filter"
  "ab::arr::map"
  "ab::arr::reduce"
  "ab::arr::find"
  "ab::arr::every"
  "ab::arr::some"
  "ab::arr::count"
  "ab::arr::first"
  "ab::arr::last"
  "ab::arr::intersect"
  "ab::arr::union"
  "ab::arr::diff"
  "ab::arr::chunk"
  "ab::arr::zip"
  "ab::arr::shuffle"
  "ab::arr::random"
)
