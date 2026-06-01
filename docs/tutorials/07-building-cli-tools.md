# Tutorial 7: Building Professional CLI Tools

This tutorial walks through building a production-quality CLI tool using AstraBash's `cli` module.

**Time:** ~25 minutes  
**Skill Level:** Intermediate  
**Prerequisites:** [Module System](02-module-system.md), [Async Tasks](03-async-tasks.md)

---

## What We're Building

A `vaultctl` CLI tool for managing secrets in a simple encrypted vault:

```
vaultctl set   --vault /path/to.vault KEY VALUE
vaultctl get   --vault /path/to.vault KEY
vaultctl list  --vault /path/to.vault
vaultctl delete --vault /path/to.vault KEY
vaultctl export --vault /path/to.vault --format env
```

---

## Step 1: CLI Declaration

Every great CLI starts with a clear specification:

```bash
#!/usr/bin/env bash
# vaultctl — Secret vault management
set -euo pipefail
source "${ASTRABASH:-${HOME}/.astrabash}/astrabash.sh"
ab::import cli log crypto json prompt

# ── CLI Definition ────────────────────────────────────────────────────────────
ab::cli::name        "vaultctl"
ab::cli::description "Manage encrypted secret vaults"
ab::cli::version     "1.0.0"

# Global options (available for all subcommands)
ab::cli::option "--vault|-V" "Vault file path" "VAULT_FILE" "${HOME}/.vault"
ab::cli::option "--key|-k"   "Encryption key (or use VAULT_KEY env)" "ENC_KEY"
ab::cli::flag   "--verbose|-v" "Verbose output"
ab::cli::flag   "--no-color"   "Disable colored output"

# Subcommands
ab::cli::subcommand "set"    "Store a secret"
ab::cli::subcommand "get"    "Retrieve a secret"
ab::cli::subcommand "list"   "List all secret keys"
ab::cli::subcommand "delete" "Remove a secret"
ab::cli::subcommand "export" "Export secrets to stdout"
ab::cli::subcommand "init"   "Initialize a new vault"

# Usage examples
ab::cli::example "vaultctl init --vault ~/.work.vault"
ab::cli::example "vaultctl set --vault ~/.work.vault DATABASE_URL postgres://..."
ab::cli::example "vaultctl get --vault ~/.work.vault DATABASE_URL"
ab::cli::example "vaultctl list"
ab::cli::example "vaultctl export --format dotenv > .env"

# Parse global args (subcommand is determined here)
ab::cli::parse "$@"
```

---

## Step 2: Vault Operations

```bash
# ── Vault internals ────────────────────────────────────────────────────────────

get_encryption_key() {
  # Priority: --key flag > VAULT_KEY env > prompt
  if [[ -n "${ENC_KEY:-}" ]]; then
    printf '%s' "${ENC_KEY}"
    return
  fi
  if [[ -n "${VAULT_KEY:-}" ]]; then
    printf '%s' "${VAULT_KEY}"
    return
  fi
  # Interactive prompt (never echo to terminal)
  ab::prompt::password "Vault password" KEY
  printf '%s' "${KEY}"
}

vault_load() {
  local vault="$1" key="$2"

  [[ -f "${vault}" ]] || ab::log::fatal "Vault not found: ${vault}"

  local encrypted
  encrypted="$(cat "${vault}")"

  local decrypted
  decrypted="$(ab::crypto::decrypt "${encrypted}" "${key}")" || \
    ab::log::fatal "Failed to decrypt vault — wrong password?"

  printf '%s' "${decrypted}"
}

vault_save() {
  local vault="$1" key="$2" data="$3"
  local encrypted
  encrypted="$(ab::crypto::encrypt "${data}" "${key}")"
  printf '%s' "${encrypted}" > "${vault}"
}
```

---

## Step 3: Subcommand Implementations

```bash
# ── Subcommands ────────────────────────────────────────────────────────────────

cmd_init() {
  ab::cli::option "--force|-f" "Overwrite existing vault" "FORCE"
  ab::cli::flag   "--force|-f" "Overwrite existing"
  ab::cli::parse_subcommand

  VAULT="$(ab::cli::get --vault)"

  if [[ -f "${VAULT}" ]]; then
    ab::cli::flag_set --force || {
      ab::prompt::confirm "Vault already exists at ${VAULT}. Overwrite?" || exit 0
    }
  fi

  KEY="$(get_encryption_key)"

  # Verify key (confirm it)
  ab::prompt::password "Confirm vault password" KEY2
  [[ "${KEY}" == "${KEY2}" ]] || ab::log::fatal "Passwords do not match"

  EMPTY="$(ab::json::object)"  # {}
  vault_save "${VAULT}" "${KEY}" "${EMPTY}"
  chmod 600 "${VAULT}"

  ab::log::success "Vault created: ${VAULT}"
}

cmd_set() {
  ab::cli::parse_subcommand

  local secret_key="${POSITIONAL[0]:-}"
  local secret_val="${POSITIONAL[1]:-}"

  [[ -n "${secret_key}" ]] || ab::log::fatal "Usage: vaultctl set KEY VALUE"
  [[ -n "${secret_val}" ]] || {
    # Read from stdin if not provided
    ab::log::info "Reading value from stdin..."
    IFS= read -r secret_val
  }

  VAULT="$(ab::cli::get --vault)"
  KEY="$(get_encryption_key)"

  DATA="$(vault_load "${VAULT}" "${KEY}")"
  DATA="$(ab::json::set "${DATA}" "${secret_key}" "${secret_val}")"
  vault_save "${VAULT}" "${KEY}" "${DATA}"

  ab::log::success "Secret stored: ${secret_key}"
}

cmd_get() {
  ab::cli::parse_subcommand

  local secret_key="${POSITIONAL[0]:-}"
  [[ -n "${secret_key}" ]] || ab::log::fatal "Usage: vaultctl get KEY"

  VAULT="$(ab::cli::get --vault)"
  KEY="$(get_encryption_key)"

  DATA="$(vault_load "${VAULT}" "${KEY}")"

  if ab::json::has "${DATA}" "${secret_key}"; then
    ab::json::get "${DATA}" "${secret_key}"
  else
    ab::log::error "Secret not found: ${secret_key}"
    exit 1
  fi
}

cmd_list() {
  ab::cli::parse_subcommand

  VAULT="$(ab::cli::get --vault)"
  KEY="$(get_encryption_key)"

  DATA="$(vault_load "${VAULT}" "${KEY}")"

  COUNT=0
  while IFS= read -r k; do
    printf '%s\n' "${k}"
    COUNT=$(( COUNT + 1 ))
  done < <(ab::json::keys "${DATA}")

  ab::log::info "${COUNT} secret(s) in vault"
}

cmd_delete() {
  ab::cli::parse_subcommand

  local secret_key="${POSITIONAL[0]:-}"
  [[ -n "${secret_key}" ]] || ab::log::fatal "Usage: vaultctl delete KEY"

  VAULT="$(ab::cli::get --vault)"
  KEY="$(get_encryption_key)"

  DATA="$(vault_load "${VAULT}" "${KEY}")"
  ab::json::has "${DATA}" "${secret_key}" || \
    ab::log::fatal "Secret not found: ${secret_key}"

  ab::prompt::confirm "Delete secret: ${secret_key}?" || exit 0

  DATA="$(ab::json::delete "${DATA}" "${secret_key}")"
  vault_save "${VAULT}" "${KEY}" "${DATA}"

  ab::log::success "Deleted: ${secret_key}"
}

cmd_export() {
  ab::cli::option "--format" "Output format (env|json|dotenv)" "FORMAT" "env"
  ab::cli::validate_enum "--format" "env" "json" "dotenv"
  ab::cli::parse_subcommand

  FORMAT="$(ab::cli::get --format)"
  VAULT="$(ab::cli::get --vault)"
  KEY="$(get_encryption_key)"

  DATA="$(vault_load "${VAULT}" "${KEY}")"

  case "${FORMAT}" in
    json)
      ab::json::pretty "${DATA}"
      ;;
    env|dotenv)
      while IFS= read -r k; do
        V="$(ab::json::get "${DATA}" "${k}")"
        printf 'export %s="%s"\n' "${k}" "${V//\"/\\\"}"
      done < <(ab::json::keys "${DATA}")
      ;;
  esac
}
```

---

## Step 4: Main Dispatch

```bash
# ── Collect positional args ────────────────────────────────────────────────────
mapfile -t POSITIONAL < <(ab::cli::get_remaining)

# ── Dispatch subcommand ────────────────────────────────────────────────────────
SUBCMD="$(ab::cli::get_subcommand)"

ab::cli::flag_set --no-color && export NO_COLOR=1
ab::cli::flag_set --verbose  && export AB_LOG_LEVEL=debug

case "${SUBCMD}" in
  init)   cmd_init   ;;
  set)    cmd_set    ;;
  get)    cmd_get    ;;
  list)   cmd_list   ;;
  delete) cmd_delete ;;
  export) cmd_export ;;
  *)
    ab::cli::help
    exit 1
    ;;
esac
```

---

## Step 5: Testing Your CLI

```bash
# Initialize vault
./vaultctl init --vault /tmp/test.vault

# Store secrets
./vaultctl set --vault /tmp/test.vault DATABASE_URL "postgres://user:pass@host/db"
./vaultctl set --vault /tmp/test.vault API_KEY "sk-abc123"
./vaultctl set --vault /tmp/test.vault REDIS_URL "redis://localhost:6379"

# Read a secret
./vaultctl get --vault /tmp/test.vault DATABASE_URL
# → postgres://user:pass@host/db

# List all keys
./vaultctl list --vault /tmp/test.vault
# → DATABASE_URL
# → API_KEY
# → REDIS_URL

# Export as .env
./vaultctl export --vault /tmp/test.vault --format dotenv > .env
cat .env
# → export DATABASE_URL="postgres://user:pass@host/db"
# → export API_KEY="sk-abc123"
# → export REDIS_URL="redis://localhost:6379"

# Delete a secret
./vaultctl delete --vault /tmp/test.vault API_KEY

# Test help
./vaultctl --help
./vaultctl set --help
```

---

## What You Learned

- **Declarative CLI**: Options, flags, subcommands, validation, auto-generated help
- **Subcommand dispatch**: Clean pattern for multi-action tools
- **Secure patterns**: Password prompting, vault encryption
- **Error handling**: Meaningful messages with `ab::log::fatal`
- **User prompts**: Confirmation and password input

---

## Next Steps

- [Tutorial 8: Real-World Deployment Automation](08-deployment-automation.md)
- [cli module reference](../api/modules/cli.md)
- [prompt module reference](../api/modules/prompt.md)
- [Plugin Development](05-plugin-development.md) — wrap your CLI as a plugin
