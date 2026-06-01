#!/usr/bin/env bash
# Manifest: time — Date/time module

AB_MODULE_ID="time"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Date/time: format, parse, arithmetic, timers, sleep, duration, timezone"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("time" "date" "timer")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::time::now"
  "ab::time::now_ms"
  "ab::time::now_ns"
  "ab::time::epoch"
  "ab::time::format"
  "ab::time::parse"
  "ab::time::iso8601"
  "ab::time::rfc3339"
  "ab::time::date"
  "ab::time::year"
  "ab::time::month"
  "ab::time::day"
  "ab::time::hour"
  "ab::time::minute"
  "ab::time::second"
  "ab::time::weekday"
  "ab::time::add"
  "ab::time::sub"
  "ab::time::diff"
  "ab::time::sleep"
  "ab::time::sleep_ms"
  "ab::time::timer_start"
  "ab::time::timer_stop"
  "ab::time::timer_elapsed"
  "ab::time::duration_human"
  "ab::time::is_before"
  "ab::time::is_after"
  "ab::time::utc"
  "ab::time::local"
  "ab::time::timezone"
)
