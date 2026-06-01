# AstraBash Native Acceleration Layer

This directory is reserved for optional native code accelerators that can
dramatically speed up specific operations. Shell remains the orchestration
layer; native binaries handle compute-intensive work.

## Planned Extensions

### Rust (preferred)
- High-performance JSON parser / transformer
- Regex engine with PCRE support
- Parallel hashing (SHA-256, Blake3)
- gRPC client bindings

### Go
- Fast network utility (port scanning, DNS resolution)
- Concurrent file operations
- Process monitoring daemon

### C
- Ultra-low-overhead timer and timing functions
- Direct system call wrappers for Linux

## Architecture

The capability layer (`runtime/capability.sh`) will automatically detect
and prefer native binaries over shell fallbacks when they are present.

Each native binary must:
1. Accept its primary input via stdin or positional args
2. Print its output to stdout
3. Exit 0 on success, non-zero on error
4. Support `--version` flag

## Building Native Extensions

```bash
# Rust
cd native/rust-json
cargo build --release
cp target/release/ab-json ../../bin/

# Go
cd native/go-net
go build -o ../../bin/ab-net .
```

## Registration

After building, register the native binary as a capability backend:

```bash
# In runtime/capability.sh — add to the capability definition:
"json:ab-json,jq,python3,node,..."
```

The runtime will automatically prefer `ab-json` if it is in PATH.
