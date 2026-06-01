#!/usr/bin/env bash
# Manifest: proc — Process management module

AB_MODULE_ID="proc"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Process management: run, kill, jobs, pipes, signals, daemon, parallel"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("process" "jobs" "parallel")
AB_MODULE_CAPABILITIES=("process_list")
AB_MODULE_EXPORTS=(
  "ab::proc::run"
  "ab::proc::run_bg"
  "ab::proc::run_parallel"
  "ab::proc::run_pipeline"
  "ab::proc::run_with_timeout"
  "ab::proc::run_retry"
  "ab::proc::kill"
  "ab::proc::kill_tree"
  "ab::proc::signal"
  "ab::proc::pid_of"
  "ab::proc::is_running"
  "ab::proc::wait_for"
  "ab::proc::wait_all"
  "ab::proc::list"
  "ab::proc::children"
  "ab::proc::parent"
  "ab::proc::cpu_pct"
  "ab::proc::mem_pct"
  "ab::proc::daemonize"
  "ab::proc::lock_pid"
  "ab::proc::release_pid"
  "ab::proc::capture"
  "ab::proc::capture_stderr"
  "ab::proc::exit_code"
)
