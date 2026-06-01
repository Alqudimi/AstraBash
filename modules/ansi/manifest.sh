#!/usr/bin/env bash
# Manifest: ansi — ANSI terminal control sequences

AB_MODULE_ID="ansi"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="ANSI escape sequences: cursor control, screen manipulation, styling, 256/true color"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("terminal" "ansi" "color" "ui" "cursor")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::ansi::cursor_up"
  "ab::ansi::cursor_down"
  "ab::ansi::cursor_left"
  "ab::ansi::cursor_right"
  "ab::ansi::cursor_pos"
  "ab::ansi::cursor_save"
  "ab::ansi::cursor_restore"
  "ab::ansi::cursor_hide"
  "ab::ansi::cursor_show"
  "ab::ansi::erase_line"
  "ab::ansi::erase_screen"
  "ab::ansi::erase_to_eol"
  "ab::ansi::scroll_up"
  "ab::ansi::scroll_down"
  "ab::ansi::bold"
  "ab::ansi::dim"
  "ab::ansi::italic"
  "ab::ansi::underline"
  "ab::ansi::blink"
  "ab::ansi::inverse"
  "ab::ansi::reset"
  "ab::ansi::fg"
  "ab::ansi::bg"
  "ab::ansi::fg256"
  "ab::ansi::bg256"
  "ab::ansi::fg_rgb"
  "ab::ansi::bg_rgb"
  "ab::ansi::strip"
  "ab::ansi::supports_color"
  "ab::ansi::color_depth"
)
