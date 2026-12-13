# ui — Terminal UI Components

The `ui` module provides high-level terminal UI components: dialogs, forms, panels, and layouts.

```bash
ab::import ui
```

---

## Info Displays

### `ab::ui::header TITLE [SUBTITLE]`

Print a section header.

```bash
ab::ui::header "Deployment Dashboard" "v2.3.0 → production"
# →
# ┌─────────────────────────────────────────┐
# │  Deployment Dashboard                   │
# │  v2.3.0 → production                   │
# └─────────────────────────────────────────┘
```

### `ab::ui::section TITLE`

Print a section divider.

```bash
ab::ui::section "Phase 1: Pre-flight Checks"
# →
# ── Phase 1: Pre-flight Checks ─────────────
```

### `ab::ui::info_box CONTENT...`

Print a bordered info box.

```bash
ab::ui::info_box \
  "Server: web-01.prod.example.com" \
  "Version: v2.3.0" \
  "Started: 2026-05-31 14:22:00"
```

### `ab::ui::stat NAME VALUE [UNIT]`

Print a key-value stat with alignment.

```bash
ab::ui::stat "Memory"    "2.4 GB" "/ 8 GB"
ab::ui::stat "CPU"       "12%"
ab::ui::stat "Requests"  "1,247"  "req/s"
ab::ui::stat "Latency"   "42"     "ms p99"
```

---

## Status Indicators

### `ab::ui::status_ok MESSAGE`

Print an OK status line.

```bash
ab::ui::status_ok   "API gateway"    # → ✔ API gateway
```

### `ab::ui::status_fail MESSAGE`

Print a failure status line.

```bash
ab::ui::status_fail "Database"       # → ✖ Database
```

### `ab::ui::status_warn MESSAGE`

Print a warning status line.

```bash
ab::ui::status_warn "Cache"          # → ⚠ Cache
```

### `ab::ui::status_pending MESSAGE`

Print a pending status.

```bash
ab::ui::status_pending "Auth service"  # → ○ Auth service
```

---

## Columns Layout

### `ab::ui::columns WIDTHS... -- CONTENT...`

Display content in aligned columns.

```bash
ab::ui::columns 20 10 8 15 -- \
  "api-gateway"   "UP"     "12ms"   "99.99%" \
  "auth-service"  "UP"     "8ms"    "99.95%" \
  "data-service"  "DOWN"   "—"      "94.20%"
```

---

## Alerts

### `ab::ui::alert_info TITLE [MESSAGE]`

Display an info alert box.

### `ab::ui::alert_success TITLE [MESSAGE]`

Display a success alert box.

### `ab::ui::alert_warning TITLE [MESSAGE]`

Display a warning alert box.

### `ab::ui::alert_error TITLE [MESSAGE]`

Display an error alert box.

```bash
ab::ui::alert_success "Deployment Complete" \
  "v2.3.0 deployed to production in 2m 34s"
# →
# ╔═══════════════════════════════╗
# ║ ✔ Deployment Complete        ║
# ║                               ║
# ║ v2.3.0 deployed to production ║
# ║ in 2m 34s                     ║
# ╚═══════════════════════════════╝
```

---

## Lists

### `ab::ui::list ITEMS...`

Print a bulleted list.

```bash
ab::ui::list "Install dependencies" "Run tests" "Build image" "Deploy"
# → • Install dependencies
# → • Run tests
# → • Build image
# → • Deploy
```

### `ab::ui::checklist ITEMS...` / `ab::ui::checklist_done ITEM`

Incremental checklist that ticks off items.

```bash
ab::ui::checklist "Lint code" "Run tests" "Build" "Deploy"
# → ☐ Lint code
# → ☐ Run tests
# → ☐ Build
# → ☐ Deploy

ab::ui::checklist_done "Lint code"
# → ☑ Lint code
```

---

## Complete Example: Deployment Dashboard

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import ui log net time

ab::ui::header "Production Deployment" "$(ab::time::date)"

SERVICES=(
  "api-gateway:api.internal:8080"
  "auth-service:auth.internal:8081"
  "data-service:data.internal:8082"
)

ab::ui::section "Service Health"

for entry in "${SERVICES[@]}"; do
  IFS=':' read -r name host port <<< "${entry}"
  if ab::net::is_reachable "${host}" "${port}" 2; then
    LATENCY="$(ab::net::latency "${host}")ms"
    ab::ui::status_ok "${name} (${LATENCY})"
  else
    ab::ui::status_fail "${name}"
  fi
done

ab::ui::section "System Resources"
ab::ui::stat "CPU"        "$(ab::os::cpu_usage)%"
ab::ui::stat "Memory"     "$(ab::format::bytes "$(ab::os::free_memory)")" \
             "/ $(ab::format::bytes "$(ab::os::total_memory)")"
ab::ui::stat "Disk /"     "$(ab::format::bytes "$(ab::sys::disk_free /)")" "free"
ab::ui::stat "Uptime"     "$(ab::time::format_duration "$(ab::os::uptime_seconds)")"

ab::ui::alert_success "Dashboard Ready" "All checks complete"
```

---

## See Also

- [color module](color.md) — raw color/style functions
- [table module](table.md) — structured table rendering
- [format module](format.md) — number/bytes/duration formatting
- [ansi module](ansi.md) — low-level terminal control
