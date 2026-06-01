# env — Environment Variables

The `env` module provides safe environment variable management with type coercion, defaults, required-value enforcement, namespaced access, and `.env` file integration.

```bash
ab::import env
```

---

## Getting Values

### `ab::env::get NAME [DEFAULT]`

Get an environment variable. Returns DEFAULT if not set.

```bash
PORT="$(ab::env::get PORT 8080)"
HOST="$(ab::env::get HOST "0.0.0.0")"
DEBUG="$(ab::env::get DEBUG "false")"
```

### `ab::env::require NAME [MESSAGE]`

Get a required environment variable. Fatal error if not set.

```bash
API_KEY="$(ab::env::require API_KEY "Set API_KEY before running this script")"
DB_URL="$(ab::env::require DATABASE_URL)"
```

### `ab::env::get_int NAME [DEFAULT]`

Get as integer. Fatal error if set but not numeric.

```bash
TIMEOUT="$(ab::env::get_int TIMEOUT 30)"
```

### `ab::env::get_bool NAME [DEFAULT]`

Get as boolean. Returns `true` or `false`. Truthy: `1`, `true`, `yes`, `on`.

```bash
if [[ "$(ab::env::get_bool DEBUG false)" == "true" ]]; then
  ab::log::set_level debug
fi
```

### `ab::env::get_list NAME [SEPARATOR] [DEFAULT]`

Get a comma (or custom) separated list as newline-separated output.

```bash
while IFS= read -r host; do
  check_host "${host}"
done < <(ab::env::get_list ALLOWED_HOSTS "," "localhost")
```

---

## Setting & Unsetting

### `ab::env::set NAME VALUE`

Set (export) an environment variable.

```bash
ab::env::set APP_ENV "production"
ab::env::set DEBUG "false"
```

### `ab::env::unset NAME`

Unset an environment variable.

```bash
ab::env::unset DEBUG
ab::env::unset TEMP_TOKEN
```

### `ab::env::set_default NAME VALUE`

Set the variable only if it is not already set.

```bash
ab::env::set_default PORT "8080"
ab::env::set_default LOG_LEVEL "info"
```

---

## Testing

### `ab::env::is_set NAME`

Exit 0 if variable is set (even if empty).

```bash
ab::env::is_set DATABASE_URL || ab::log::fatal "DATABASE_URL not configured"
```

### `ab::env::is_not_set NAME`

Exit 0 if variable is NOT set.

```bash
ab::env::is_not_set RUNNING_IN_CI && ab::log::info "Local development mode"
```

### `ab::env::is_truthy NAME`

Exit 0 if variable is set to a truthy value (`1`, `true`, `yes`, `on`).

```bash
ab::env::is_truthy VERBOSE && ab::log::set_level debug
```

### `ab::env::is_falsy NAME`

Exit 0 if variable is falsy or unset.

---

## Listing & Filtering

### `ab::env::list`

Print all environment variables as `NAME=VALUE` pairs.

```bash
ab::env::list
```

### `ab::env::list_prefix PREFIX`

List all variables starting with PREFIX.

```bash
ab::env::list_prefix "APP_"
ab::env::list_prefix "DATABASE_"
```

### `ab::env::keys`

Print all variable names (one per line).

```bash
ab::env::keys | grep "^AB_"
```

---

## Namespaces

### `ab::env::namespace NAME`

Create a namespaced variable accessor. All subsequent `get`/`set` calls use the namespace as a prefix.

```bash
ab::env::namespace "APP"

# Now accesses APP_DEBUG, APP_PORT, APP_HOST automatically
DEBUG="$(ab::env::get DEBUG false)"   # reads APP_DEBUG
PORT="$(ab::env::get PORT 8080)"      # reads APP_PORT
```

### `ab::env::push`

Save current environment state.

```bash
ab::env::push
ab::env::set TEMP_VAR "test"
do_work
ab::env::pop   # restore original state
```

### `ab::env::pop`

Restore previously saved environment state.

---

## .env File Support

### `ab::env::load_file PATH [OPTIONS]`

Load a `.env` file into the current environment.

```bash
ab::env::load_file .env
ab::env::load_file /etc/myapp/.env --overwrite   # overwrite existing vars
ab::env::load_file .env.local --prefix "APP_"    # prefix all keys
```

**Supported `.env` syntax:**

```bash
# Comments are ignored
KEY=simple_value
KEY_WITH_QUOTES="value with spaces"
KEY_SINGLE='single quoted'
MULTI_WORD="hello world"
WITH_EXPORT=export MY_VAR=value
```

### `ab::env::write_file PATH [PREFIX]`

Write current environment variables to a `.env` file.

```bash
ab::env::write_file /tmp/.env "APP_"   # write only APP_* vars
```

---

## CI/CD Helpers

### `ab::env::is_ci`

Exit 0 if running in a CI environment (detects GitHub Actions, GitLab CI, CircleCI, Jenkins, Travis, etc.).

```bash
ab::env::is_ci && ab::log::info "Running in CI"
```

### `ab::env::ci_name`

Print the CI platform name.

```bash
ab::env::ci_name   # → github-actions, gitlab-ci, circleci, jenkins, travis
```

### `ab::env::require_ci KEY [MESSAGE]`

Require a CI-specific secret to be injected.

```bash
DEPLOY_KEY="$(ab::env::require_ci DEPLOY_SSH_KEY "Add DEPLOY_SSH_KEY to CI secrets")"
```

---

## Production Example: Multi-Environment Configuration

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import env log

# Load environment-specific config
APP_ENV="$(ab::env::get APP_ENV "development")"

ENV_FILE=".env.${APP_ENV}"
[[ -f "${ENV_FILE}" ]] && ab::env::load_file "${ENV_FILE}"
[[ -f ".env.local" ]] && ab::env::load_file ".env.local" --overwrite

# Apply defaults
ab::env::set_default PORT "8080"
ab::env::set_default LOG_LEVEL "info"
ab::env::set_default DB_POOL_SIZE "10"

# Require mandatory values
API_KEY="$(ab::env::require API_KEY)"
DB_URL="$(ab::env::require DATABASE_URL)"

# Configure from env
ab::log::set_level "$(ab::env::get LOG_LEVEL "info")"
ab::env::is_truthy VERBOSE && ab::log::set_level debug

ab::log::info "Environment: ${APP_ENV}"
ab::log::info "Port: $(ab::env::get PORT)"
ab::log::info "DB pool: $(ab::env::get_int DB_POOL_SIZE)"
```

---

## See Also

- [dotenv module](dotenv.md) — advanced `.env` parsing
- [config module](config.md) — hierarchical configuration management
- [os module](os.md) — OS-level environment access
