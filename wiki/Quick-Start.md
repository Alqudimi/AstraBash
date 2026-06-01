# Quick Start

Get productive with AstraBash in under 5 minutes.

## Step 1: Install

```bash
git clone https://github.com/Alqudimi/AstraBash.git
bash AstraBash/install.sh --yes
source ~/.bashrc   # or: source ~/.zshrc
```

## Step 2: Write Your First Script

```bash
cat > hello.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh

ab::import log str math

name="world"
ab::log::info "Hello, $(ab::str::upper "${name}")!"
ab::log::success "2 + 2 = $(ab::math::add 2 2)"
ab::log::warn "This is a warning"
EOF

bash hello.sh
```

## Step 3: Try Async Tasks

```bash
cat > async_demo.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import task log

# IMPORTANT: never use $() with run_async
ab::task::run_async bash -c 'sleep 2; echo "background result"'
TID="${_AB_TASK_LAST_ID}"   # always use _AB_TASK_LAST_ID

ab::log::info "Task ${TID} running in background..."
ab::log::info "Doing other work..."

ab::task::wait "${TID}"
ab::log::success "Task output: $(ab::task::output "${TID}")"
EOF

bash async_demo.sh
```

## Step 4: Explore Available Modules

```bash
# List all modules
ab::registry::list_modules

# Get help
ab help
ab info
ab list
```

## Key Concepts

| Concept | Example |
|---|---|
| Import a module | `ab::import str` |
| Call a function | `ab::str::trim "  hello  "` |
| Start async task | `ab::task::run_async sleep 5; TID="${_AB_TASK_LAST_ID}"` |
| Wait for task | `ab::task::wait "${TID}"` |
| Get task output | `ab::task::output "${TID}"` |
| Acquire a lock | `ab::lock::acquire "name"` |

## Next Steps

1. [Tutorial 1: Hello, AstraBash!](../docs/tutorials/01-hello-astrabash.md)
2. [Tutorial 2: Data Structures](../docs/tutorials/02-data-structures.md)
3. [Tutorial 3: Async Tasks](../docs/tutorials/03-async-tasks.md)
4. [Module API Reference](Module-API-Reference)
