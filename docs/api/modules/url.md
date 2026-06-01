# url — URL Manipulation

The `url` module provides URL parsing, construction, encoding, and manipulation.

```bash
ab::import url
```

---

## Parsing

### `ab::url::parse URL`

Parse a URL into components. Sets `_AB_URL_SCHEME`, `_AB_URL_HOST`, `_AB_URL_PORT`, `_AB_URL_PATH`, `_AB_URL_QUERY`, `_AB_URL_FRAGMENT`.

```bash
ab::url::parse "https://api.example.com:8080/v1/users?active=true&page=2#results"

echo "${_AB_URL_SCHEME}"    # → https
echo "${_AB_URL_HOST}"      # → api.example.com
echo "${_AB_URL_PORT}"      # → 8080
echo "${_AB_URL_PATH}"      # → /v1/users
echo "${_AB_URL_QUERY}"     # → active=true&page=2
echo "${_AB_URL_FRAGMENT}"  # → results
```

### `ab::url::scheme URL`

Extract the scheme.

```bash
ab::url::scheme "https://example.com"   # → https
ab::url::scheme "ftp://ftp.example.com" # → ftp
```

### `ab::url::host URL`

Extract the hostname (without port).

```bash
ab::url::host "https://api.example.com:8080/path"  # → api.example.com
```

### `ab::url::port URL`

Extract the port, or the default for the scheme if not specified.

```bash
ab::url::port "https://example.com:8080"  # → 8080
ab::url::port "https://example.com"       # → 443
ab::url::port "http://example.com"        # → 80
```

### `ab::url::path URL`

Extract the path component.

```bash
ab::url::path "https://example.com/v1/users?q=test"  # → /v1/users
```

### `ab::url::query URL`

Extract the raw query string.

```bash
ab::url::query "https://example.com/search?q=hello&lang=en"  # → q=hello&lang=en
```

### `ab::url::query_param URL PARAM`

Get a specific query parameter value.

```bash
ab::url::query_param "https://example.com?page=3&limit=20" "page"  # → 3
ab::url::query_param "https://example.com?page=3&limit=20" "limit" # → 20
```

---

## Construction

### `ab::url::build SCHEME HOST [PATH] [PARAMS...]`

Build a URL from components.

```bash
ab::url::build "https" "api.example.com" "/v1/search" \
  "q=hello world" "limit=10" "page=1"
# → https://api.example.com/v1/search?q=hello%20world&limit=10&page=1
```

### `ab::url::add_param URL PARAM VALUE`

Add a query parameter to an existing URL.

```bash
ab::url::add_param "https://api.example.com/search" "q" "hello world"
# → https://api.example.com/search?q=hello%20world
```

### `ab::url::add_params URL [PARAM=VALUE...]`

Add multiple parameters.

```bash
ab::url::add_params "https://api.example.com" "q=hello" "limit=10" "page=2"
```

### `ab::url::remove_param URL PARAM`

Remove a query parameter.

```bash
ab::url::remove_param "https://example.com?page=2&debug=1" "debug"
# → https://example.com?page=2
```

---

## Encoding

### `ab::url::encode STRING`

Percent-encode a string for use in URLs.

```bash
ab::url::encode "hello world & more"   # → hello%20world%20%26%20more
ab::url::encode "user@example.com"     # → user%40example.com
```

### `ab::url::decode STRING`

Decode a percent-encoded string.

```bash
ab::url::decode "hello%20world%20%26%20more"  # → hello world & more
```

### `ab::url::encode_path PATH`

Encode a path component (preserves `/`).

```bash
ab::url::encode_path "/path/to/my file.txt"  # → /path/to/my%20file.txt
```

---

## Validation

### `ab::url::valid URL`

Exit 0 if URL has a valid format.

```bash
ab::url::valid "https://example.com"        # → 0 (valid)
ab::url::valid "not a url"                  # → 1 (invalid)
ab::url::valid "ftp://ftp.example.com/pub"  # → 0 (valid)
```

### `ab::url::is_https URL`

Exit 0 if URL uses HTTPS.

```bash
ab::url::is_https "https://example.com" && echo "secure"
```

---

## Joining

### `ab::url::join BASE PATH`

Join a base URL with a relative path (handles trailing/leading slashes).

```bash
ab::url::join "https://api.example.com/v1" "users/42"
# → https://api.example.com/v1/users/42

ab::url::join "https://api.example.com/v1/" "/users/42"
# → https://api.example.com/v1/users/42
```

---

## Production Example: API Client

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import url http json log

API_BASE="https://api.example.com/v1"

api_get() {
  local endpoint="$1"
  shift
  local full_url
  full_url="$(ab::url::join "${API_BASE}" "${endpoint}")"

  # Add any query params
  local params=("$@")
  if [[ "${#params[@]}" -gt 0 ]]; then
    full_url="$(ab::url::add_params "${full_url}" "${params[@]}")"
  fi

  ab::http::get_json "${full_url}" \
    "Authorization: Bearer ${API_TOKEN}" \
    "Accept: application/json"
}

# Get users with pagination
PAGE=1
while true; do
  RESPONSE="$(api_get "users" "page=${PAGE}" "limit=100")"
  COUNT="$(ab::json::get "${RESPONSE}" "data.length")"

  [[ "${COUNT}" -eq 0 ]] && break

  ab::json::get "${RESPONSE}" "data[*].email" | while IFS= read -r email; do
    ab::log::info "  ${email}"
  done

  PAGE=$(( PAGE + 1 ))
done
```

---

## See Also

- [http module](http.md) — HTTP client (uses url encoding internally)
- [net module](net.md) — connectivity checks
- [str module](str.md) — general string manipulation
