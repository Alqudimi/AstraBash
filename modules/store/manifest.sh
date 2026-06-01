#!/usr/bin/env bash
# Manifest: store — Persistent typed key-value store

AB_MODULE_ID="store"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Persistent typed key-value store with namespaces, TTL, and atomic writes"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=("json" "crypto")
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("store" "persistence" "kv" "data")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::store::open"
  "ab::store::close"
  "ab::store::set"
  "ab::store::get"
  "ab::store::has"
  "ab::store::delete"
  "ab::store::keys"
  "ab::store::values"
  "ab::store::count"
  "ab::store::clear"
  "ab::store::flush"
  "ab::store::dump"
  "ab::store::import"
  "ab::store::export"
  "ab::store::incr"
  "ab::store::decr"
  "ab::store::append"
  "ab::store::ttl_set"
  "ab::store::ttl_get"
  "ab::store::evict_expired"
  "ab::store::list_stores"
  "ab::store::destroy"
  "ab::store::snapshot"
  "ab::store::restore"
  "ab::store::transaction_begin"
  "ab::store::transaction_commit"
  "ab::store::transaction_rollback"
)
