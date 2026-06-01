#!/usr/bin/env bash
# Manifest: queue — FIFO / LIFO / priority queue

AB_MODULE_ID="queue"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="FIFO, LIFO, and priority queues backed by associative arrays"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("queue" "data-structure" "fifo" "stack")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::queue::new"
  "ab::queue::push"
  "ab::queue::pop"
  "ab::queue::peek"
  "ab::queue::size"
  "ab::queue::is_empty"
  "ab::queue::flush"
  "ab::queue::to_array"
  "ab::queue::destroy"
  "ab::queue::new_stack"
  "ab::queue::push_priority"
  "ab::queue::pop_priority"
)
