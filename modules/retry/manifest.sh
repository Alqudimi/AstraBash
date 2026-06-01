#!/usr/bin/env bash
# Manifest: retry — Advanced retry patterns with backoff

AB_MODULE_ID="retry"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Retry helpers: exponential backoff, jitter, rate limiting, circuit breaker"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("log" "math")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("retry" "resilience" "backoff" "reliability")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::retry::run"
  "ab::retry::exponential"
  "ab::retry::linear"
  "ab::retry::until"
  "ab::retry::with_timeout"
  "ab::retry::circuit_breaker_open"
  "ab::retry::circuit_breaker_close"
  "ab::retry::circuit_breaker_run"
  "ab::retry::set_default_max"
  "ab::retry::set_default_delay"
)
