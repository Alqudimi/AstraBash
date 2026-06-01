#!/usr/bin/env bash
# Manifest: watch — File and directory change monitoring

AB_MODULE_ID="watch"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Monitor files and directories for changes; trigger callbacks on events"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("events" "log")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("watch" "inotify" "files" "monitor")
AB_MODULE_CAPABILITIES=("inotifywait")
AB_MODULE_EXPORTS=(
  "ab::watch::file"
  "ab::watch::dir"
  "ab::watch::stop"
  "ab::watch::stop_all"
  "ab::watch::on_change"
  "ab::watch::on_create"
  "ab::watch::on_delete"
  "ab::watch::on_modify"
  "ab::watch::poll"
  "ab::watch::list"
  "ab::watch::debounce"
)
