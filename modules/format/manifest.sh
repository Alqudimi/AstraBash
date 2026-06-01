#!/usr/bin/env bash
# Manifest: format — Data formatting utilities

AB_MODULE_ID="format"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Formatting: bytes, durations, numbers, percentages, tables, CSV/TSV, JSON escaping"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("str")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("format" "text" "table" "csv" "output")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::format::bytes"
  "ab::format::duration_s"
  "ab::format::duration_ms"
  "ab::format::number"
  "ab::format::percent"
  "ab::format::truncate"
  "ab::format::pad_right"
  "ab::format::pad_left"
  "ab::format::center"
  "ab::format::csv_row"
  "ab::format::tsv_row"
  "ab::format::json_str"
  "ab::format::table"
  "ab::format::banner"
  "ab::format::hr"
)
