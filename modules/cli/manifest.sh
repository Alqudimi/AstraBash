#!/usr/bin/env bash
# Manifest: cli — CLI framework module

AB_MODULE_ID="cli"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="CLI framework: argument parsing, flags, subcommands, help generation, completion"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=("ui")
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("cli" "args" "commands")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::cli::init"
  "ab::cli::add_command"
  "ab::cli::add_flag"
  "ab::cli::add_option"
  "ab::cli::add_arg"
  "ab::cli::parse"
  "ab::cli::get_flag"
  "ab::cli::get_option"
  "ab::cli::get_arg"
  "ab::cli::get_command"
  "ab::cli::has_flag"
  "ab::cli::help"
  "ab::cli::usage"
  "ab::cli::version"
  "ab::cli::run"
  "ab::cli::complete"
  "ab::cli::complete_install"
  "ab::cli::error"
)
