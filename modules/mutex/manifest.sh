#!/usr/bin/env bash
# Manifest: mutex — Named mutex / semaphore system

AB_MODULE_ID="mutex"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Named mutexes: acquire/release/with scoped execution, stale lock detection, owner tracking"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("mutex" "lock" "concurrency" "sync")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::mutex::acquire"
  "ab::mutex::release"
  "ab::mutex::with"
  "ab::mutex::try_acquire"
  "ab::mutex::is_held"
  "ab::mutex::owner"
  "ab::mutex::list"
  "ab::mutex::release_all"
  "ab::mutex::wait"
)
