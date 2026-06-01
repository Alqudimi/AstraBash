# Cookbook: Network and API Patterns

> Production-ready HTTP and API patterns with AstraBash's `http`, `retry`, `json`, and `task`
> modules. All recipes include error handling, timeout management, and cloud-safe patterns.

---

## Table of Contents

- [REST API Client](#rest-api-client)
- [Parallel API Calls](#parallel-api-calls)
- [Polling with Exponential Backoff](#polling-with-exponential-backoff)
- [Rate-Limited API Calls](#rate-limited-api-calls)
- [Webhook Sender with Retry](#webhook-sender-with-retry)
- [OAuth2 Token Management](#oauth2-token-management)
- [GraphQL Client](#graphql-client)
- [Server-Sent Events Consumer](#server-sent-events-consumer)
- [Health Check Aggregator](#health-check-aggregator)
- [API Load Tester](#api-load-tester)

---

## REST API Client

A reusable, production-grade REST API client:

```bash
#!/usr/bin/env bash
# api-client.sh — reusable REST API client
set -euo pipefail

source astrabash.sh
ab::import log http json retry

# ── Configuration ─────────────────────────────────────────────────────────────
API_BASE="${API_BASE_URL:?API_BASE_URL is required}"
API_TOKEN="${API_TOKEN:?API_TOKEN is required}"
REQUEST_TIMEOUT="${API_TIMEOUT:-30}"
MAX_RETRIES="${API_MAX_RETRIES:-3}"

# ── Private helpers ────────────────────────────────────────────────────────────
_api_headers() {
  echo "Authorization: Bearer ${API_TOKEN}"
  echo "Accept: application/json"
  echo "Content-Type: application/json"
  echo "User-Agent: my-app/1.0 (AstraBash)"
}

_api_request() {
  local method="$1" path="$2" body="${3:-}"

  local url="${API_BASE}${path}"

  ab::retry::run \
    --attempts "${MAX_RETRIES}" \
    --delay 2 \
    --exponential \
    --max-delay 30 \
    bash -c "
      if [[ '${method}' == 'GET' ]]; then
        ab::http::get '${url}' \
          'Authorization: Bearer ${API_TOKEN}' \
          'Accept: application/json' \
          'User-Agent: my-app/1.0 (AstraBash)'
      else
        ab::http::post '${url}' '${body}' \
          'Authorization: Bearer ${API_TOKEN}' \
          'Content-Type: application/json'
      fi
    "
}

# ── Public API functions ───────────────────────────────────────────────────────

api_get_users() {
  local limit="${1:-20}" offset="${2:-0}"
  _api_request GET "/users?limit=${limit}&offset=${offset}"
}

api_get_user() {
  local user_id="${1:?user_id required}"
  _api_request GET "/users/${user_id}"
}

api_create_user() {
  local name="${1:?}" email="${2:?}" role="${3:-viewer}"
  _api_request POST "/users" "{\"name\":\"${name}\",\"email\":\"${email}\",\"role\":\"${role}\"}"
}

api_update_user() {
  local user_id="${1:?}" fields="${2:?}"
  _api_request PATCH "/users/${user_id}" "${fields}"
}

api_delete_user() {
  local user_id="${1:?}"
  _api_request DELETE "/users/${user_id}"
}

# ── Example usage ─────────────────────────────────────────────────────────────

# List users
response="$(api_get_users 10)"
total="$(ab::json::get "${response}" ".total")"
ab::log::info "Total users: ${total}"

# Create a user
new_user="$(api_create_user "Alice Smith" "alice@example.com" "admin")"
user_id="$(ab::json::get "${new_user}" ".id")"
ab::log::success "Created user: ${user_id}"

# Get user details
user="$(api_get_user "${user_id}")"
name="$(ab::json::get "${user}" ".name")"
ab::log::info "User name: ${name}"
```

---

## Parallel API Calls

Fan out multiple API requests simultaneously:

```bash
#!/usr/bin/env bash
# parallel-api.sh — parallel API requests
set -euo pipefail

source astrabash.sh
ab::import log http json task format

API_BASE="${API_BASE_URL:?}"
API_TOKEN="${API_TOKEN:?}"

# Fetch multiple users in parallel
fetch_user_data() {
  declare -a user_ids=( "$@" )

  local start_ms; start_ms="$(ab::compat::hrtime_ms)"
  ab::log::info "Fetching ${#user_ids[@]} users in parallel..."

  # Start all requests simultaneously
  declare -a tids=()
  for user_id in "${user_ids[@]}"; do
    ab::task::run_async bash -c "
      source '${AB_ROOT_DIR}/astrabash.sh'
      AB_PLUGINS_ENABLED=0
      ab::import http json
      ab::http::get '${API_BASE}/users/${user_id}' \
        'Authorization: Bearer ${API_TOKEN}'
    "
    tids+=( "${_AB_TASK_LAST_ID}" )
  done

  # Collect results
  declare -a results=()
  declare -a errors=()

  for i in "${!user_ids[@]}"; do
    tid="${tids[${i}]}"
    user_id="${user_ids[${i}]}"

    if ab::task::wait "${tid}" 30; then
      output="$(ab::task::output "${tid}")"
      name="$(ab::json::get "${output}" ".name" 2>/dev/null || echo "unknown")"
      results+=( "${user_id}:${name}" )
    else
      errors+=( "${user_id}" )
    fi
  done

  local elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
  ab::log::success "Fetched ${#results[@]} users in $(ab::format::duration_ms "${elapsed}")"
  [[ "${#errors[@]}" -gt 0 ]] && ab::log::warn "Failed: ${errors[*]}"

  printf '%s\n' "${results[@]}"
}

fetch_user_data 1 2 3 4 5 6 7 8 9 10
```

---

## Polling with Exponential Backoff

Wait for an async operation to complete:

```bash
#!/usr/bin/env bash
# poll-job.sh — poll an API for job completion with exponential backoff
set -euo pipefail

source astrabash.sh
ab::import log http json retry

wait_for_job() {
  local job_id="${1:?}"
  local api_base="${2:?}"
  local api_token="${3:?}"
  local max_wait="${4:-300}"   # 5 minutes default

  ab::log::info "Waiting for job ${job_id} (timeout: ${max_wait}s)..."

  local start_time; start_time="$(date +%s)"
  local attempt=0
  local delay=5
  local max_delay=60

  while true; do
    attempt=$(( attempt + 1 ))
    local now; now="$(date +%s)"
    local elapsed=$(( now - start_time ))

    if [[ "${elapsed}" -ge "${max_wait}" ]]; then
      ab::log::error "Job ${job_id} timed out after ${max_wait}s"
      return 1
    fi

    # Check job status
    local response
    response="$(ab::http::get "${api_base}/jobs/${job_id}" \
      "Authorization: Bearer ${api_token}" 2>/dev/null || echo '{"status":"error"}')"

    local status; status="$(ab::json::get "${response}" ".status" 2>/dev/null || echo "error")"

    case "${status}" in
      completed|success|done)
        ab::log::success "Job ${job_id} completed after ${elapsed}s (${attempt} polls)"
        ab::json::get "${response}" ".result" 2>/dev/null || true
        return 0
        ;;
      failed|error)
        local error_msg; error_msg="$(ab::json::get "${response}" ".error" 2>/dev/null || echo "unknown")"
        ab::log::error "Job ${job_id} failed: ${error_msg}"
        return 1
        ;;
      pending|running|processing)
        local progress; progress="$(ab::json::get "${response}" ".progress" 2>/dev/null || echo "?")"
        ab::log::debug "Job ${job_id}: ${status} (${progress}%, elapsed ${elapsed}s, attempt ${attempt})"
        ;;
      *)
        ab::log::warn "Job ${job_id}: unknown status '${status}'"
        ;;
    esac

    # Exponential backoff
    sleep "${delay}"
    delay=$(( delay * 2 ))
    [[ "${delay}" -gt "${max_delay}" ]] && delay="${max_delay}"
  done
}

# Start a long-running job
response="$(ab::http::post "${API_BASE}/jobs" \
  '{"type":"export","format":"csv","dataset":"users"}' \
  "Authorization: Bearer ${API_TOKEN}" \
  "Content-Type: application/json")"
job_id="$(ab::json::get "${response}" ".job_id")"

ab::log::info "Started job: ${job_id}"

# Wait for it
result="$(wait_for_job "${job_id}" "${API_BASE}" "${API_TOKEN}" 300)"
ab::log::info "Job result: ${result}"
```

---

## Rate-Limited API Calls

Client-side rate limiting to stay within API quotas:

```bash
#!/usr/bin/env bash
# rate-limited.sh — client-side API rate limiting
set -euo pipefail

source astrabash.sh
ab::import log http store

RATE_LIMIT_MAX="${RATE_LIMIT_MAX:-100}"     # calls per window
RATE_LIMIT_WINDOW="${RATE_LIMIT_WINDOW:-60}" # window in seconds

rate_limited_call() {
  local url="${1:?url required}"; shift
  local extra_headers=( "$@" )

  local window_key
  window_key="api_rl_$(( $(date +%s) / RATE_LIMIT_WINDOW ))"

  while true; do
    # Read current count for this window
    local count=0
    count="$(ab::cache::l1::get "${window_key}" 2>/dev/null || echo 0)"

    if [[ "${count}" -lt "${RATE_LIMIT_MAX}" ]]; then
      # Increment and proceed
      ab::cache::l1::set "${window_key}" "$(( count + 1 ))" "${RATE_LIMIT_WINDOW}"
      break
    fi

    # Rate limited — wait for next window
    local now; now="$(date +%s)"
    local window_end=$(( (now / RATE_LIMIT_WINDOW + 1) * RATE_LIMIT_WINDOW ))
    local wait_secs=$(( window_end - now + 1 ))

    ab::log::warn "Rate limit reached (${count}/${RATE_LIMIT_MAX}) — waiting ${wait_secs}s"
    sleep "${wait_secs}"
  done

  ab::http::get "${url}" "${extra_headers[@]}"
}

# Fetch 200 pages — rate-limited to 100/minute
for page in $(seq 1 200); do
  data="$(rate_limited_call "${API_BASE}/items?page=${page}" \
    "Authorization: Bearer ${API_TOKEN}")"

  count="$(ab::json::get "${data}" ".items | length" 2>/dev/null || echo 0)"
  ab::log::info "Page ${page}: ${count} items"

  [[ "${count}" -eq 0 ]] && break   # no more pages
done
```

---

## Webhook Sender with Retry

Reliably send webhooks with delivery tracking:

```bash
#!/usr/bin/env bash
# webhook-sender.sh — reliable webhook delivery
set -euo pipefail

source astrabash.sh
ab::import log http json retry store

WEBHOOK_URL="${1:?WEBHOOK_URL required}"
MAX_RETRIES="${2:-3}"

send_webhook() {
  local event_type="${1:?}"
  local payload="${2:?}"
  local delivery_id; delivery_id="$(date +%s%N | sha256sum | head -c 16)"

  ab::log::info "Sending webhook: ${event_type} (ID: ${delivery_id})"

  # Build event envelope
  local envelope
  envelope="$(ab::json::object \
    "id" "${delivery_id}" \
    "type" "${event_type}" \
    "timestamp" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "payload" "${payload}")"

  # Send with retry
  local attempt=0
  local success=false

  while [[ "${attempt}" -lt "${MAX_RETRIES}" ]]; do
    attempt=$(( attempt + 1 ))

    local response_code
    response_code="$(curl -s -o /dev/null -w '%{http_code}' \
      -X POST "${WEBHOOK_URL}" \
      -H "Content-Type: application/json" \
      -H "X-Webhook-ID: ${delivery_id}" \
      -H "X-Event-Type: ${event_type}" \
      -d "${envelope}" \
      --max-time 15 \
      2>/dev/null || echo "ERR")"

    if [[ "${response_code}" =~ ^2 ]]; then
      success=true
      break
    fi

    ab::log::warn "Delivery attempt ${attempt}/${MAX_RETRIES} failed (HTTP ${response_code})"
    if [[ "${attempt}" -lt "${MAX_RETRIES}" ]]; then
      sleep $(( 2 ** attempt ))   # 2s, 4s, 8s
    fi
  done

  if "${success}"; then
    ab::log::success "Webhook delivered: ${delivery_id}"
    return 0
  else
    ab::log::error "Webhook delivery failed after ${MAX_RETRIES} attempts: ${delivery_id}"
    # Store failed delivery for later retry
    ab::store::set "failed_webhook_${delivery_id}" "${envelope}" 86400
    return 1
  fi
}

# Usage
send_webhook "user.created" '{"user_id":"usr-123","email":"alice@example.com"}'
send_webhook "order.completed" '{"order_id":"ord-456","amount":99.99}'
```

---

## OAuth2 Token Management

Handle OAuth2 tokens with automatic refresh:

```bash
#!/usr/bin/env bash
# oauth2.sh — OAuth2 token management with auto-refresh
set -euo pipefail

source astrabash.sh
ab::import log http json cache

OAUTH_TOKEN_URL="${OAUTH_TOKEN_URL:?}"
OAUTH_CLIENT_ID="${OAUTH_CLIENT_ID:?}"
OAUTH_CLIENT_SECRET="${OAUTH_CLIENT_SECRET:?}"

# Get a valid access token (fetches or refreshes as needed)
oauth2_get_token() {
  local scope="${1:-}"
  local cache_key="oauth2_token_$(printf '%s' "${scope}" | sha256sum | head -c 8)"

  # Check L1 cache (in-memory, no disk read)
  if ab::cache::l1::has "${cache_key}"; then
    ab::cache::l1::get "${cache_key}"
    return 0
  fi

  # Cache miss — fetch new token
  ab::log::debug "Fetching new OAuth2 token..."

  local scope_param=""
  [[ -n "${scope}" ]] && scope_param="&scope=$(printf '%s' "${scope}" | jq -sRr @uri)"

  local response
  response="$(curl -sf -X POST "${OAUTH_TOKEN_URL}" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=client_credentials&client_id=${OAUTH_CLIENT_ID}&client_secret=${OAUTH_CLIENT_SECRET}${scope_param}")"

  local token; token="$(ab::json::get "${response}" ".access_token")"
  local expires_in; expires_in="$(ab::json::get "${response}" ".expires_in" 2>/dev/null || echo 3600)"

  # Cache with TTL (expire 60 seconds early to avoid using expired tokens)
  local ttl=$(( expires_in - 60 ))
  ab::cache::l1::set "${cache_key}" "${token}" "${ttl}"

  printf '%s' "${token}"
}

# Make an authenticated API call
api_call() {
  local method="$1" url="$2" body="${3:-}"

  local token
  token="$(oauth2_get_token "read write")"

  if [[ "${method}" == "GET" ]]; then
    ab::http::get "${url}" "Authorization: Bearer ${token}"
  else
    ab::http::post "${url}" "${body}" \
      "Authorization: Bearer ${token}" \
      "Content-Type: application/json"
  fi
}

# Usage — token is automatically fetched and cached
data="$(api_call GET "https://api.example.com/data")"
ab::log::info "Got data: $(ab::json::get "${data}" ".count") records"

result="$(api_call POST "https://api.example.com/items" '{"name":"test"}')"
ab::log::success "Created: $(ab::json::get "${result}" ".id")"
```

---

## GraphQL Client

GraphQL queries and mutations:

```bash
#!/usr/bin/env bash
# graphql.sh — GraphQL client helper
set -euo pipefail

source astrabash.sh
ab::import log http json

GRAPHQL_URL="${GRAPHQL_URL:?}"
GRAPHQL_TOKEN="${GRAPHQL_TOKEN:?}"

# Execute a GraphQL query or mutation
gql() {
  local query="${1:?query required}"
  local variables="${2:-{}}"

  # Build request body
  local body
  body="{\"query\":$(printf '%s' "${query}" | jq -Rs .),\"variables\":${variables}}"

  local response
  response="$(ab::http::post "${GRAPHQL_URL}" "${body}" \
    "Authorization: Bearer ${GRAPHQL_TOKEN}" \
    "Content-Type: application/json")"

  # Check for GraphQL errors
  local errors
  errors="$(ab::json::get "${response}" ".errors" 2>/dev/null || echo "null")"
  if [[ "${errors}" != "null" && "${errors}" != "[]" ]]; then
    local error_msg; error_msg="$(ab::json::get "${response}" ".errors[0].message")"
    ab::error::throw "GraphQL error: ${error_msg}"
  fi

  # Return just the data
  ab::json::get "${response}" ".data"
}

# Example queries
list_users() {
  gql '
    query ListUsers($limit: Int, $offset: Int) {
      users(limit: $limit, offset: $offset) {
        id
        name
        email
        createdAt
      }
    }
  ' "{\"limit\": 20, \"offset\": 0}"
}

create_user() {
  local name="${1:?}" email="${2:?}"
  gql '
    mutation CreateUser($name: String!, $email: String!) {
      createUser(input: { name: $name, email: $email }) {
        id
        name
      }
    }
  ' "{\"name\": \"${name}\", \"email\": \"${email}\"}"
}

# Usage
users="$(list_users)"
count="$(ab::json::get "${users}" ".users | length")"
ab::log::info "Found ${count} users"

new_user="$(create_user "Bob Jones" "bob@example.com")"
user_id="$(ab::json::get "${new_user}" ".createUser.id")"
ab::log::success "Created user: ${user_id}"
```

---

## Health Check Aggregator

Collect health metrics from multiple services simultaneously:

```bash
#!/usr/bin/env bash
# health-aggregator.sh — comprehensive health check aggregation
set -euo pipefail

source astrabash.sh
ab::import log task http json format

SERVICES_CONFIG="${1:-services.json}"

# Load services from JSON config
# services.json: [{"name":"api","url":"https://api.example.com/health","expected":200}]
declare -a service_names=()
declare -A service_urls=()
declare -A service_expected=()

while IFS= read -r service; do
  name="$(ab::json::get "${service}" ".name")"
  url="$(ab::json::get "${service}" ".url")"
  expected="$(ab::json::get "${service}" ".expected" 2>/dev/null || echo "200")"
  service_names+=( "${name}" )
  service_urls["${name}"]="${url}"
  service_expected["${name}"]="${expected}"
done < <(cat "${SERVICES_CONFIG}" | ab::json::get "." ".[].@base64d")

TIMEOUT=15
START_MS="$(ab::compat::hrtime_ms)"

# Check all services in parallel
declare -A tids=()
for name in "${service_names[@]}"; do
  url="${service_urls[${name}]}"
  ab::task::run_async bash -c "
    START=\$(date +%s%3N 2>/dev/null || echo 0)
    CODE=\$(curl -s -o /tmp/health_${name}.body -w '%{http_code}' \\
      --max-time '${TIMEOUT}' '${url}' 2>/dev/null || echo 'ERR')
    END=\$(date +%s%3N 2>/dev/null || echo 0)
    MS=\$(( END - START ))
    printf '%s %d' \"\${CODE}\" \"\${MS}\"
  "
  tids["${name}"]="${_AB_TASK_LAST_ID}"
done

# Collect and report
healthy=0
degraded=0
down=0

printf '\nService Health Report — %s\n' "$(date '+%Y-%m-%d %H:%M:%S UTC')"
printf '%s\n' "$(printf '─%.0s' {1..70})"
printf '%-20s %-10s %-10s %-10s\n' "SERVICE" "STATUS" "HTTP" "LATENCY"
printf '%s\n' "$(printf '─%.0s' {1..70})"

for name in "${service_names[@]}"; do
  ab::task::wait "${tids[${name}]}" $(( TIMEOUT + 5 )) || true
  result="$(ab::task::output "${tids[${name}]}" 2>/dev/null || echo "ERR 0")"
  code="${result%% *}"
  ms="${result##* }"
  expected="${service_expected[${name}]}"

  if [[ "${code}" == "${expected}" ]]; then
    status="✔ HEALTHY"
    healthy=$(( healthy + 1 ))
  elif [[ "${code}" == "ERR" ]]; then
    status="✖ DOWN"
    down=$(( down + 1 ))
  else
    status="⚠ DEGRADED"
    degraded=$(( degraded + 1 ))
  fi

  printf '%-20s %-10s %-10s %s\n' "${name}" "${status}" "${code}" "${ms}ms"
done

printf '%s\n' "$(printf '─%.0s' {1..70})"

total="${#service_names[@]}"
elapsed=$(( $(ab::compat::hrtime_ms) - START_MS ))
printf 'Summary: %d/%d healthy (%d degraded, %d down) — checked in %s\n' \
  "${healthy}" "${total}" "${degraded}" "${down}" "$(ab::format::duration_ms "${elapsed}")"

[[ "${down}" -gt 0 ]] && exit 1
[[ "${degraded}" -gt 0 ]] && exit 2
exit 0
```
