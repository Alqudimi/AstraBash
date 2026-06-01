#!/usr/bin/env bash
# Manifest: task — Background task manager and job queue

AB_MODULE_ID="task"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Background task manager: async jobs, job queues, parallel execution, results"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("log" "proc")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("task" "async" "parallel" "jobs" "concurrency")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::task::run"
  "ab::task::run_async"
  "ab::task::run_parallel"
  "ab::task::run_pool"
  "ab::task::run_pipeline"
  "ab::task::wait"
  "ab::task::wait_all"
  "ab::task::wait_any"
  "ab::task::cancel"
  "ab::task::cancel_all"
  "ab::task::status"
  "ab::task::result"
  "ab::task::exit_code"
  "ab::task::output"
  "ab::task::list"
  "ab::task::is_running"
  "ab::task::is_done"
  "ab::task::is_failed"
  "ab::task::cleanup"
  "ab::task::set_max_jobs"
  "ab::task::get_max_jobs"
  "ab::task::on_complete"
  "ab::task::on_fail"
  "ab::task::throttle"
  "ab::task::map"
  "ab::task::filter"
  "ab::task::reduce"
)
