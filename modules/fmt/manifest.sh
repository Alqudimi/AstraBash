#!/usr/bin/env bash
# Manifest: fmt — Advanced terminal formatting and layout engine

AB_MODULE_ID="fmt"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Advanced formatting: tables, trees, progress, columns, boxes, diff output"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str" "ui")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("fmt" "formatting" "terminal" "table" "core")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::fmt::table"
  "ab::fmt::table_simple"
  "ab::fmt::tree"
  "ab::fmt::tree_node"
  "ab::fmt::columns"
  "ab::fmt::box"
  "ab::fmt::box_double"
  "ab::fmt::section"
  "ab::fmt::kv"
  "ab::fmt::kv_table"
  "ab::fmt::badge"
  "ab::fmt::progress"
  "ab::fmt::progress_bar"
  "ab::fmt::diff"
  "ab::fmt::json_pretty"
  "ab::fmt::number"
  "ab::fmt::bytes"
  "ab::fmt::duration"
  "ab::fmt::percent"
  "ab::fmt::list"
  "ab::fmt::ordered_list"
  "ab::fmt::code"
  "ab::fmt::ruler"
  "ab::fmt::wrap"
  "ab::fmt::align_left"
  "ab::fmt::align_right"
  "ab::fmt::align_center"
  "ab::fmt::terminal_width"
  "ab::fmt::strip_ansi"
  "ab::fmt::visible_len"
)
