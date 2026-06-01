#!/usr/bin/env bash
# Manifest: crypto — Cryptography and hashing module

AB_MODULE_ID="crypto"
AB_MODULE_VERSION="2.0.0"
AB_MODULE_DESCRIPTION="Crypto: hash, hmac, encrypt, decrypt, sign, random — auto-selects openssl/python"
AB_MODULE_AUTHOR="AstraBash"
AB_MODULE_LAZY=1
AB_MODULE_DEPS=()
AB_MODULE_OPTIONAL_DEPS=()
AB_MODULE_REQUIRES=()
AB_MODULE_COMPAT=("bash4" "bash5" "zsh")
AB_MODULE_TAGS=("crypto" "security" "hash")
AB_MODULE_CAPABILITIES=("hash_sha256" "hash_sha1" "hash_md5" "ssl" "base64")
AB_MODULE_EXPORTS=(
  "ab::crypto::sha256"
  "ab::crypto::sha1"
  "ab::crypto::md5"
  "ab::crypto::sha512"
  "ab::crypto::hmac_sha256"
  "ab::crypto::base64_encode"
  "ab::crypto::base64_decode"
  "ab::crypto::random_bytes"
  "ab::crypto::random_hex"
  "ab::crypto::random_string"
  "ab::crypto::uuid"
  "ab::crypto::encrypt_aes"
  "ab::crypto::decrypt_aes"
  "ab::crypto::hash_file"
  "ab::crypto::verify_hash"
  "ab::crypto::pbkdf2"
  "ab::crypto::bcrypt_hash"
  "ab::crypto::bcrypt_verify"
  "ab::crypto::jwt_decode"
)
