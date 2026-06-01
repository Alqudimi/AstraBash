#!/usr/bin/env bash
# Manifest: http — HTTP client module

AB_MODULE_ID="http"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="HTTP client: GET/POST/PUT/DELETE, headers, auth, retry — auto-selects curl/wget"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("json")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("http" "network" "api")
AB_MODULE_CAPABILITIES=("http")
AB_MODULE_EXPORTS=(
  "ab::http::get"
  "ab::http::post"
  "ab::http::put"
  "ab::http::patch"
  "ab::http::delete"
  "ab::http::head"
  "ab::http::download"
  "ab::http::upload"
  "ab::http::set_header"
  "ab::http::set_auth"
  "ab::http::set_timeout"
  "ab::http::set_retry"
  "ab::http::set_user_agent"
  "ab::http::status_code"
  "ab::http::response_headers"
  "ab::http::url_encode"
  "ab::http::url_decode"
  "ab::http::build_query"
)
