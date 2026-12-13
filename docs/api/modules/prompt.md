# prompt — Interactive Input

The `prompt` module provides interactive terminal input with validation, defaults, and secret handling.

```bash
ab::import prompt
```

---

## Text Input

### `ab::prompt::ask QUESTION [DEFAULT]`

Ask a question and read user input.

```bash
NAME="$(ab::prompt::ask "What is your name?" "Alice")"
# → What is your name? [Alice]: _

HOST="$(ab::prompt::ask "Database host:" "localhost")"
PORT="$(ab::prompt::ask "Database port:" "5432")"
```

### `ab::prompt::ask_required QUESTION`

Ask until non-empty input is provided.

```bash
EMAIL="$(ab::prompt::ask_required "Email address:")"
```

### `ab::prompt::ask_with_validation QUESTION VALIDATOR [DEFAULT]`

Ask until input passes a validator function.

```bash
is_valid_port() { [[ "$1" =~ ^[0-9]+$ ]] && [[ "$1" -ge 1 && "$1" -le 65535 ]]; }
PORT="$(ab::prompt::ask_with_validation "Port:" is_valid_port "8080")"
```

---

## Secret Input

### `ab::prompt::ask_secret QUESTION`

Read input without echoing (for passwords and API keys).

```bash
PASSWORD="$(ab::prompt::ask_secret "Database password:")"
API_KEY="$(ab::prompt::ask_secret "Enter your API key:")"
```

### `ab::prompt::ask_secret_confirmed QUESTION`

Ask for a secret and confirmation. Repeats if they don't match.

```bash
PASSWORD="$(ab::prompt::ask_secret_confirmed "New password:")"
```

---

## Yes/No

### `ab::prompt::confirm QUESTION [DEFAULT]`

Ask yes/no question. Returns 0 for yes, 1 for no.

```bash
ab::prompt::confirm "Deploy to production?" "no" && deploy
ab::prompt::confirm "Delete all data?" || { echo "Aborted"; exit 0; }
```

### `ab::prompt::yes_or_no QUESTION`

Require explicit `yes` or `no` (no default).

```bash
ab::prompt::yes_or_no "Are you sure you want to proceed?" || exit 0
```

---

## Selection

### `ab::prompt::select QUESTION OPTIONS...`

Present numbered options. Print the chosen option.

```bash
ENV="$(ab::prompt::select "Deploy to which environment?" \
  "development" "staging" "production")"
# → 1) development
# → 2) staging
# → 3) production
# → Choose [1-3]: _
```

### `ab::prompt::select_multiple QUESTION OPTIONS...`

Allow selecting multiple items (comma-separated numbers).

```bash
MODULES="$(ab::prompt::select_multiple "Which modules to install?" \
  "str" "log" "json" "http" "task")"
# → Returns space-separated selected items
```

---

## Menus

### `ab::prompt::menu TITLE ITEMS...`

Show a navigable menu. Returns selected item.

```bash
ACTION="$(ab::prompt::menu "What would you like to do?" \
  "🚀 Deploy application" \
  "📊 View metrics" \
  "🔧 Configure settings" \
  "🚪 Exit")"
```

---

## Spinners During Work

```bash
# Ask questions first, then work
SERVER="$(ab::prompt::ask "Server hostname:")"
ab::prompt::confirm "Deploy ${APP_VERSION} to ${SERVER}?" || exit 0

ab::import spinner
ab::spinner::start "Deploying..."
do_deployment "${SERVER}"
ab::spinner::stop success
```

---

## Non-Interactive Fallback

```bash
# Auto-accept defaults in CI/CD (detect non-interactive)
if [[ ! -t 0 ]]; then
  # stdin is not a terminal — use defaults
  NAME="${NAME:-default-name}"
  PORT="${PORT:-8080}"
else
  NAME="$(ab::prompt::ask "Name:" "default-name")"
  PORT="$(ab::prompt::ask "Port:" "8080")"
fi
```

---

## Full Interactive Setup Wizard

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import prompt log validate

ab::log::info "── AstraBash Setup Wizard ──"
echo ""

# Collect settings
DB_HOST="$(ab::prompt::ask "Database host:" "localhost")"

is_valid_port() { ab::validate::is_integer "$1" && [[ "$1" -ge 1 && "$1" -le 65535 ]]; }
DB_PORT="$(ab::prompt::ask_with_validation "Database port:" is_valid_port "5432")"

is_valid_name() { [[ "${#1}" -ge 3 && "${#1}" -le 50 ]]; }
DB_NAME="$(ab::prompt::ask_with_validation "Database name:" is_valid_name "myapp")"

DB_USER="$(ab::prompt::ask_required "Database user:")"
DB_PASS="$(ab::prompt::ask_secret_confirmed "Database password:")"

DEPLOY_ENV="$(ab::prompt::select "Environment:" "development" "staging" "production")"

echo ""
ab::log::info "── Configuration Summary ──"
ab::log::info "Database: ${DB_USER}@${DB_HOST}:${DB_PORT}/${DB_NAME}"
ab::log::info "Environment: ${DEPLOY_ENV}"

ab::prompt::confirm "Save this configuration?" "yes" || exit 0

# Write config
cat > .env.local << EOF
DB_HOST=${DB_HOST}
DB_PORT=${DB_PORT}
DB_NAME=${DB_NAME}
DB_USER=${DB_USER}
DB_PASSWORD=${DB_PASS}
APP_ENV=${DEPLOY_ENV}
EOF

ab::log::info "Configuration saved to .env.local"
```

---

## See Also

- [cli module](cli.md) — non-interactive CLI argument parsing
- [validate module](validate.md) — input validation functions
- [spinner module](spinner.md) — progress during after input
