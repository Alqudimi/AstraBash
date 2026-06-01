#!/usr/bin/env bash
# Manifest: color — Color and theme management system

AB_MODULE_ID="color"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Color/theme system: ANSI codes, 256-color, truecolor, theme management"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("color" "ansi" "terminal" "theme" "ui")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::color::supported"
  "ab::color::depth"
  "ab::color::ansi"
  "ab::color::bg"
  "ab::color::fg"
  "ab::color::reset"
  "ab::color::bold"
  "ab::color::dim"
  "ab::color::italic"
  "ab::color::underline"
  "ab::color::blink"
  "ab::color::inverse"
  "ab::color::strike"
  "ab::color::rgb"
  "ab::color::rgb_bg"
  "ab::color::hex"
  "ab::color::hex_bg"
  "ab::color::color256"
  "ab::color::color256_bg"
  "ab::color::strip"
  "ab::color::wrap"
  "ab::color::paint"
  "ab::color::theme_set"
  "ab::color::theme_get"
  "ab::color::theme_load"
  "ab::color::theme_list"
  "ab::color::gradient"
  "ab::color::palette"
  "ab::color::disable"
  "ab::color::enable"
  "ab::color::is_enabled"
)
