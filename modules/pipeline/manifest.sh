#!/usr/bin/env bash
# Manifest: pipeline — Composable data transformation pipelines

AB_MODULE_ID="pipeline"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Chainable pipeline operators: map, filter, reduce, tap, batch, parallel"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("task")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("pipeline" "functional" "data" "transform")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::pipeline::new"
  "ab::pipeline::map"
  "ab::pipeline::filter"
  "ab::pipeline::reduce"
  "ab::pipeline::tap"
  "ab::pipeline::take"
  "ab::pipeline::skip"
  "ab::pipeline::sort"
  "ab::pipeline::unique"
  "ab::pipeline::flatten"
  "ab::pipeline::batch"
  "ab::pipeline::run"
  "ab::pipeline::to_array"
  "ab::pipeline::destroy"
)
