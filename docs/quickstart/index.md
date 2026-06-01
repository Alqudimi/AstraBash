# Quick Start

Get from zero to a working AstraBash script in under 5 minutes.

---

## Prerequisites

AstraBash installed and shell integration active. If not:

```bash
git clone https://github.com/Alqudimi/AstraBash.git
bash AstraBash/install.sh --yes
source ~/.bashrc
```

---

## Your First Script

Create `hello.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log str math

ab::log::info "AstraBash v${AB_VERSION} ready"
ab::log::success "Hello, $(ab::str::upper "world")!"
ab::log::info "2 + 2 = $(ab::math::add 2 2)"
```

Run it:
```bash
bash hello.sh
```

---

## The Core Pattern

Every AstraBash script follows this structure:

```bash
#!/usr/bin/env bash
set -euo pipefail          # strict mode — required
source astrabash.sh         # boot the runtime

ab::import log str task     # import modules you need

# Your code using ab::<module>::<function> pattern
ab::log::info "Starting..."
```

---

## 5 Things to Know

### 1. Always `set -euo pipefail`

AstraBash requires strict mode. Every file starts with these two lines.

### 2. Import What You Need

```bash
ab::import log        # only load logging
ab::import log str    # load multiple at once
# Import is idempotent — calling it multiple times is safe
```

### 3. The Namespace Pattern

All functions follow `ab::<module>::<verb>`:

```bash
ab::str::trim "  hello  "          # string functions
ab::math::add 10 20                # math functions
ab::log::info "message"            # logging functions
ab::task::run_async sleep 5        # async task functions
```

### 4. The Task Golden Rule

**Never use `$()` with `run_async`:**

```bash
# ❌ WRONG — blocks 5 seconds
TID="$(ab::task::run_async sleep 5)"

# ✅ CORRECT — returns immediately
ab::task::run_async sleep 5
TID="${_AB_TASK_LAST_ID}"
```

### 5. Boot Mode Controls Speed

```bash
AB_BOOT_MODE=minimal   # kernel only — fastest
AB_BOOT_MODE=fast      # lazy loading — default
AB_BOOT_MODE=scan      # rescan after module changes
```

---

## A Real Example: Parallel Downloads

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log format

URLS=(
  "https://api.github.com/repos/Alqudimi/AstraBash"
  "https://api.github.com/users/Alqudimi"
  "https://api.github.com/repos/Alqudimi/AstraBash/releases"
)

start_ms="$(ab::compat::hrtime_ms)"

# Start all downloads in parallel
declare -A tids=()
for url in "${URLS[@]}"; do
  ab::task::run_async curl -sf "${url}"
  tids["${url}"]="${_AB_TASK_LAST_ID}"
done

# Collect results
for url in "${URLS[@]}"; do
  ab::task::wait "${tids[${url}]}"
  size="${#$(ab::task::output "${tids[${url}]}")}"
  ab::log::success "${url##*/}: $(ab::format::bytes "${size}")"
done

elapsed=$(( $(ab::compat::hrtime_ms) - start_ms ))
ab::log::info "Total: $(ab::format::duration_ms "${elapsed}")"
```

---

## Next Steps

| Topic | Link |
|---|---|
| Full module list and API | [API Reference](../api/index.md) |
| Step-by-step tutorials | [Tutorial 1: Hello, AstraBash!](../tutorials/01-hello-astrabash.md) |
| Real-world examples | [Cookbook](../cookbook/index.md) |
| Create your own module | [Creating Modules](../module-system/creating-modules.md) |
| Performance tuning | [Performance Guide](../../PERFORMANCE.md) |
