#!/usr/bin/env bash
# Manifest: bench — Micro-benchmarking utilities

AB_MODULE_ID="bench"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Measure and compare function/command execution time with statistics"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("math" "fmt")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("bench" "performance" "timing" "profiling")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::bench::run"
  "ab::bench::compare"
  "ab::bench::time_ms"
  "ab::bench::time_ns"
  "ab::bench::stats"
  "ab::bench::report"
  "ab::bench::warmup"
  "ab::bench::baseline"
  "ab::bench::assert_faster"
)
