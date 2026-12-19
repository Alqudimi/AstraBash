#!/usr/bin/env bash
# Manifest: archive — Archive pack/unpack/list/verify with sha256 sidecars

AB_MODULE_ID="archive"
AB_MODULE_VERSION="1.0.0"
AB_MODULE_DESCRIPTION="Archives: pack/unpack/list/verify for tar, tar.gz/tgz and zip — sha256 sidecar checksums, path-traversal and symlink-target guards, no zip dependency for tar work"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=("tar")
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("archive" "tar" "tgz" "zip" "pack" "unpack" "backup" "checksum" "sha256")
AB_MODULE_CAPABILITIES=()
AB_MODULE_EXPORTS=(
  "ab::archive::pack"
  "ab::archive::unpack"
  "ab::archive::list"
  "ab::archive::verify"
)
