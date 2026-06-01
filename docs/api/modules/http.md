# http — HTTP Client

The `http` module provides a portable HTTP client with automatic backend selection, retry support, header management, response parsing, and file downloads.

```bash
ab::import http
```

**Backend selection:** `curl` is preferred; falls back to `wget`. Check with `AB_CAP_HTTP`.

---

## GET Requests

### `ab::http::get URL [HEADERS...]`

HTTP GET. Prints response body to stdout. Exits non-zero on failure.

```bash
# Simple GET
BODY="$(ab::http::get "https://api.github.com/zen")"

# With custom headers
BODY="$(ab::http::get "https://api.github.com/user" \
  "Authorization: Bearer ${GITHUB_TOKEN}" \
  "Accept: application/vnd.github.v3+json")"
```

### `ab::http::get_json URL [HEADERS...]`

Like `get` but validates the response is JSON.

```bash
DATA="$(ab::http::get_json "https://api.example.com/v1/users")"
```

### `ab::http::get_silent URL [HEADERS...]`

GET with all output suppressed. Returns exit code only.

```bash
ab::http::get_silent "https://api.example.com/health" && echo "up"
```

---

## POST/PUT/PATCH/DELETE

### `ab::http::post URL BODY [HEADERS...]`

HTTP POST.

```bash
# JSON POST
RESPONSE="$(ab::http::post \
  "https://api.example.com/users" \
  '{"name":"Alice","email":"alice@example.com"}' \
  "Content-Type: application/json" \
  "Authorization: Bearer ${TOKEN}")"

# Form POST
RESPONSE="$(ab::http::post \
  "https://api.example.com/auth" \
  "username=admin&password=secret" \
  "Content-Type: application/x-www-form-urlencoded")"
```

### `ab::http::put URL BODY [HEADERS...]`

HTTP PUT.

```bash
ab::http::put \
  "https://api.example.com/users/42" \
  '{"name":"Alice Smith"}' \
  "Content-Type: application/json"
```

### `ab::http::patch URL BODY [HEADERS...]`

HTTP PATCH.

### `ab::http::delete URL [HEADERS...]`

HTTP DELETE.

```bash
ab::http::delete \
  "https://api.example.com/users/42" \
  "Authorization: Bearer ${TOKEN}"
```

---

## Status & Response Metadata

### `ab::http::status_code URL [HEADERS...]`

Print only the HTTP status code.

```bash
CODE="$(ab::http::status_code "https://example.com")"
[[ "${CODE}" == "200" ]] || ab::log::error "Unexpected status: ${CODE}"
```

### `ab::http::head URL [HEADERS...]`

Send HEAD request. Prints response headers.

```bash
ab::http::head "https://example.com/file.tar.gz" | grep "Content-Length"
```

### `ab::http::is_ok URL [HEADERS...]`

Exit 0 if the URL returns HTTP 2xx.

```bash
ab::http::is_ok "https://api.example.com/health" || \
  ab::log::fatal "Service is not healthy"
```

### `ab::http::response_header URL HEADER_NAME [HEADERS...]`

Get a specific response header value.

```bash
CONTENT_TYPE="$(ab::http::response_header "https://api.example.com" "content-type")"
ETAG="$(ab::http::response_header "https://example.com/resource" "etag")"
```

---

## File Transfer

### `ab::http::download URL OUTPUT_FILE [HEADERS...]`

Download a file with progress reporting.

```bash
ab::http::download \
  "https://example.com/release.tar.gz" \
  "/tmp/release.tar.gz"

# With auth
ab::http::download \
  "https://private.example.com/artifact.zip" \
  "/tmp/artifact.zip" \
  "Authorization: Bearer ${TOKEN}"
```

### `ab::http::download_if_modified URL OUTPUT_FILE [HEADERS...]`

Download only if the remote file is newer (uses `ETag` / `Last-Modified`).

```bash
ab::http::download_if_modified \
  "https://example.com/config.json" \
  "/etc/app/config.json"
```

### `ab::http::upload URL FILE [HEADERS...]`

Upload a file with multipart form data.

```bash
ab::http::upload \
  "https://api.example.com/upload" \
  "/path/to/file.csv" \
  "Authorization: Bearer ${TOKEN}"
```

---

## Configuration

### `ab::http::set_timeout CONNECT TOTAL`

Set connection and total timeouts in seconds.

```bash
ab::http::set_timeout 5 30   # 5s connect, 30s total
```

### `ab::http::set_retries N [DELAY]`

Set automatic retry count and delay.

```bash
ab::http::set_retries 3 2   # 3 retries, 2s delay
```

### `ab::http::set_proxy URL`

Set HTTP proxy.

```bash
ab::http::set_proxy "http://proxy.example.com:8080"
```

### `ab::http::set_insecure`

Disable SSL certificate verification (development only).

```bash
# WARNING: insecure — only for local development
ab::http::set_insecure
```

### `ab::http::set_user_agent STRING`

Set the User-Agent header.

```bash
ab::http::set_user_agent "MyDeployTool/1.0"
```

### `ab::http::set_max_redirects N`

Set maximum number of redirects to follow.

```bash
ab::http::set_max_redirects 0   # don't follow redirects
```

---

## URL Utilities

### `ab::http::encode_url STRING`

Percent-encode for URL.

```bash
QUERY="$(ab::http::encode_url "hello world & more")"
# → hello%20world%20%26%20more
```

### `ab::http::build_url BASE [PARAMS...]`

Build a URL with query parameters.

```bash
URL="$(ab::http::build_url "https://api.example.com/search" \
  "q=hello world" "limit=10" "page=2")"
# → https://api.example.com/search?q=hello%20world&limit=10&page=2
```

---

## Checking Backend Availability

```bash
if [[ "${AB_CAP_HTTP}" == "none" ]]; then
  ab::log::fatal "Neither curl nor wget is available"
fi

ab::log::info "HTTP backend: ${AB_CAP_HTTP}"   # → curl or wget
```

---

## Production Example: GitHub API Client

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import http json log retry

GITHUB_API="https://api.github.com"
HEADERS=(
  "Authorization: Bearer ${GITHUB_TOKEN:?GITHUB_TOKEN required}"
  "Accept: application/vnd.github.v3+json"
  "X-GitHub-Api-Version: 2022-11-28"
)

# Get latest release
get_latest_release() {
  local repo="$1"
  local response
  response="$(ab::retry::run --max 3 \
    ab::http::get_json "${GITHUB_API}/repos/${repo}/releases/latest" \
    "${HEADERS[@]}")"

  ab::json::get "${response}" "tag_name"
}

# Create release
create_release() {
  local repo="$1" tag="$2" name="$3" notes="$4"
  local body
  body="$(ab::json::object \
    "tag_name" "${tag}" \
    "name" "${name}" \
    "body" "${notes}" \
    "draft" "false" \
    "prerelease" "false")"

  ab::http::post \
    "${GITHUB_API}/repos/${repo}/releases" \
    "${body}" \
    "${HEADERS[@]}" \
    "Content-Type: application/json"
}

LATEST="$(get_latest_release "Alqudimi/AstraBash")"
ab::log::info "Latest release: ${LATEST}"
```

---

## See Also

- [retry module](retry.md) — automatic retry for HTTP calls
- [json module](json.md) — parse JSON API responses
- [net module](net.md) — connectivity checks before HTTP calls
