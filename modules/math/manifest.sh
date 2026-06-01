#!/usr/bin/env bash
# Manifest: math — Mathematics module

AB_MODULE_ID="math"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Math: arithmetic, rounding, random, conversion, statistics — pure bash builtins"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("math" "numbers" "arithmetic")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::math::add"
  "ab::math::sub"
  "ab::math::mul"
  "ab::math::div"
  "ab::math::mod"
  "ab::math::pow"
  "ab::math::abs"
  "ab::math::min"
  "ab::math::max"
  "ab::math::clamp"
  "ab::math::floor"
  "ab::math::ceil"
  "ab::math::round"
  "ab::math::sqrt"
  "ab::math::log"
  "ab::math::is_int"
  "ab::math::is_float"
  "ab::math::random"
  "ab::math::random_range"
  "ab::math::sum"
  "ab::math::avg"
  "ab::math::median"
  "ab::math::to_hex"
  "ab::math::from_hex"
  "ab::math::to_binary"
  "ab::math::from_binary"
  "ab::math::to_octal"
  "ab::math::to_human_bytes"
  "ab::math::from_human_bytes"
  "ab::math::percent"
  "ab::math::gcd"
  "ab::math::lcm"
)
