#!/usr/bin/env bash
# Manifest: table — Advanced tabular data rendering

AB_MODULE_ID="table"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Render data in formatted tables with borders, colors, alignment, and sorting"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("color" "str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("table" "output" "ui" "display")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::table::new"
  "ab::table::add_header"
  "ab::table::add_row"
  "ab::table::set_style"
  "ab::table::set_align"
  "ab::table::render"
  "ab::table::render_csv"
  "ab::table::render_tsv"
  "ab::table::sort_by"
  "ab::table::filter"
  "ab::table::from_csv"
  "ab::table::from_tsv"
  "ab::table::count"
  "ab::table::clear"
  "ab::table::destroy"
)
