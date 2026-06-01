#!/usr/bin/env bash
# Manifest: template — Advanced template engine (Mustache/Jinja2-inspired)

AB_MODULE_ID="template"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Advanced template engine: variables, loops, conditionals, filters, partials"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=("str")
AB_MODULE_OPTIONAL_DEPS=("json" "file")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("template" "text" "rendering" "codegen")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::template::render"
  "ab::template::render_file"
  "ab::template::render_to_file"
  "ab::template::set_var"
  "ab::template::set_vars"
  "ab::template::get_var"
  "ab::template::unset_var"
  "ab::template::clear_vars"
  "ab::template::register_filter"
  "ab::template::register_partial"
  "ab::template::load_partial"
  "ab::template::escape_html"
  "ab::template::escape_shell"
  "ab::template::include"
  "ab::template::new_context"
  "ab::template::push_context"
  "ab::template::pop_context"
  "ab::template::from_env"
)
