# Boot Sequence

Detailed walkthrough of what happens when `source astrabash.sh` is executed.

See full docs: [docs/runtime/boot-sequence.md](../docs/runtime/boot-sequence.md)

## Quick Overview

```
source astrabash.sh
    │
    ├── [1] Double-source guard check
    ├── [2] Set AB_VERSION, AB_ROOT_DIR, AB_BOOT_MODE, AB_SHELL
    ├── [3] source runtime/kernel.sh
    │   ├── [4] Load 14 subsystems (compat → registry → ... → plugin)
    │   ├── [5] Module discovery (mode-dependent)
    │   ├── [6] Capability detection
    │   └── [7] Plugin activation (if AB_PLUGINS_ENABLED=1)
    └── [8] Emit BOOT_COMPLETE
```

## Boot Mode Effect on Step [5]

| Mode | What Happens |
|---|---|
| `ultra` | Read `generated/manifests.cache` — zero subshells |
| `minimal` | Skip discovery — no modules registered until `ab::import` |
| `fast` | Read `generated/autoload.map` — O(1) per-function |
| `scan` | `find modules/ -name manifest.sh` + parse each |
| `preload` | `fast` + eagerly source all `AB_MODULE_LAZY=0` modules |

## Timing (Bare Metal)

| Step | Duration |
|---|---|
| 14 subsystem sources | ~30ms total |
| Module discovery (fast) | ~15ms |
| Capability detection | ~5ms |
| Plugin activation (none) | ~0ms |
| **Total (fast mode)** | **~50ms** |

## Profiling

```bash
AB_PROFILER_ENABLED=1 source astrabash.sh
# Profiler report printed to stderr

# Or just time it:
time AB_BOOT_MODE=fast bash -c 'source astrabash.sh; echo done'
time AB_BOOT_MODE=minimal bash -c 'source astrabash.sh; echo done'
time AB_BOOT_MODE=ultra bash -c 'source astrabash.sh; echo done'
```

## After Boot is Complete

Once `BOOT_COMPLETE` fires, the following are always available without `ab::import`:
- All 14 runtime subsystem functions (`ab::registry::*`, `ab::lock::*`, `ab::events::*`, etc.)
- The `ab::import` function itself
- `AB_VERSION`, `AB_ROOT_DIR`, `AB_BOOT_MODE`, `AB_SHELL` environment variables
