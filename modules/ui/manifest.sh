#!/usr/bin/env bash
# Manifest: ui — Terminal UI module

AB_MODULE_ID="ui"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Terminal UI: colors, tables, progress bars, spinners, dialogs, menus"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("ui" "terminal" "tui")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::ui::color"
  "ab::ui::bold"
  "ab::ui::italic"
  "ab::ui::underline"
  "ab::ui::dim"
  "ab::ui::strike"
  "ab::ui::reset"
  "ab::ui::print"
  "ab::ui::println"
  "ab::ui::success"
  "ab::ui::info"
  "ab::ui::warn"
  "ab::ui::error"
  "ab::ui::header"
  "ab::ui::divider"
  "ab::ui::box"
  "ab::ui::table"
  "ab::ui::list"
  "ab::ui::progress_bar"
  "ab::ui::spinner_start"
  "ab::ui::spinner_stop"
  "ab::ui::spinner_update"
  "ab::ui::prompt"
  "ab::ui::confirm"
  "ab::ui::select"
  "ab::ui::multiselect"
  "ab::ui::password"
  "ab::ui::banner"
  "ab::ui::code_block"
  "ab::ui::badge"
  "ab::ui::clear"
  "ab::ui::cursor_hide"
  "ab::ui::cursor_show"
  "ab::ui::supports_color"
  "ab::ui::terminal_width"
  "ab::ui::terminal_height"
)
