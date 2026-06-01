# spinner — Terminal Spinners

The `spinner` module provides animated terminal spinners for indicating background work in interactive CLI applications.

```bash
ab::import spinner
```

---

## Basic Usage

### `ab::spinner::start [LABEL] [STYLE]`

Start a spinner. The spinner animates in the background.

```bash
ab::spinner::start "Processing..."
do_long_work
ab::spinner::stop
```

### `ab::spinner::stop [STATUS]`

Stop the spinner. Status: `success` (default), `failure`, `warning`, `info`.

```bash
ab::spinner::stop            # ✔ (green check)
ab::spinner::stop success    # ✔ Processing...
ab::spinner::stop failure    # ✖ Processing...
ab::spinner::stop warning    # ⚠ Processing...
```

### `ab::spinner::update LABEL`

Change the spinner label while it's running.

```bash
ab::spinner::start "Connecting..."
connect_to_database
ab::spinner::update "Running migrations..."
run_migrations
ab::spinner::stop success
```

---

## Spinner Styles

| Style | Frames | Description |
|---|---|---|
| `dots` | `⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏` | Braille dots (default) |
| `dots2` | `⣾⣽⣻⢿⡿⣟⣯⣷` | Braille variant |
| `line` | `\|\-/` | Classic line spinner |
| `circle` | `◴◷◶◵` | Circle segments |
| `arrow` | `←↖↑↗→↘↓↙` | Rotating arrow |
| `bounce` | `▁▃▄▅▆▇▆▅▄▃` | Bouncing bar |
| `star` | `✶✸✹✺✹✷` | Star burst |
| `earth` | `🌍🌎🌏` | Earth globe |
| `clock` | `🕛🕐🕑...` | Clock faces |
| `pong` | `▐⠂ ▌...` | Pong game |

```bash
ab::spinner::start "Deploying..." dots2
ab::spinner::start "Uploading..."  bounce
ab::spinner::start "Thinking..."   earth
```

---

## Color Configuration

### `ab::spinner::set_color COLOR`

Set the spinner animation color.

```bash
ab::spinner::set_color cyan
ab::spinner::set_color bright_yellow
```

### `ab::spinner::set_success_color COLOR`

Color for the success indicator.

### `ab::spinner::set_failure_color COLOR`

Color for the failure indicator.

---

## Speed Control

### `ab::spinner::set_interval MS`

Set animation frame interval in milliseconds (default: 80ms).

```bash
ab::spinner::set_interval 50    # faster
ab::spinner::set_interval 200   # slower
```

---

## Named Spinners

Run multiple independent spinners:

```bash
# Start named spinners
ab::spinner::start_named "db" "Connecting to database..."
ab::spinner::start_named "cache" "Warming cache..."
ab::spinner::start_named "api" "Checking API health..."

# Parallel work
connect_db &
warm_cache &
check_api &
wait

# Stop each
ab::spinner::stop_named "db" success
ab::spinner::stop_named "cache" success
ab::spinner::stop_named "api" success
```

---

## With Tasks

```bash
ab::import task spinner

ab::task::run_async do_long_operation
TID="${_AB_TASK_LAST_ID}"

ab::spinner::start "Working..."

while ab::task::is_running "${TID}"; do
  sleep 0.1
done

if ab::task::exit_code "${TID}" == "0"; then
  ab::spinner::stop success
else
  ab::spinner::stop failure
fi
```

---

## Conditional Display

```bash
# Only show spinner if terminal is interactive
if ab::ansi::is_tty; then
  ab::spinner::start "Processing..."
  do_work
  ab::spinner::stop
else
  ab::log::info "Processing..."
  do_work
  ab::log::success "Done"
fi
```

---

## Production Example: Deployment Steps

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import spinner log

run_step() {
  local label="$1" cmd="$2"

  ab::spinner::start "${label}"
  if eval "${cmd}" >/dev/null 2>&1; then
    ab::spinner::stop success
  else
    ab::spinner::stop failure
    ab::log::fatal "Step failed: ${label}"
  fi
}

run_step "Running tests"         "make test"
run_step "Building Docker image" "docker build -t myapp:latest ."
run_step "Pushing to registry"   "docker push myapp:latest"
run_step "Deploying to staging"  "kubectl apply -f k8s/staging/"
run_step "Health check"          "curl -sf https://staging.example.com/health"

ab::log::success "Deployment complete!"
```

---

## See Also

- [color module](color.md) — spinner colors
- [ansi module](ansi.md) — underlying terminal control
- [task module](../index.md#task) — async operations with spinners
