#!/usr/bin/env bash
# Manifest: units — Human-friendly unit conversions

AB_MODULE_ID="units"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Unit conversions: bytes <-> KB/MB/GB/KiB/MiB/GiB, human sizes, durations (s to 1h 2m 3s), temperature (C/F/K) — pure shell, integer math, no external tools"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("units" "conversion" "bytes" "duration" "temperature" "human")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::units::to_human"
  "ab::units::parse_human"
  "ab::units::convert_bytes"
  "ab::units::to_duration"
  "ab::units::parse_duration"
  "ab::units::temp_convert"
)
