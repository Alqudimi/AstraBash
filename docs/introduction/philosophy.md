# AstraBash Philosophy

> *"Complex shell programs should be well-engineered shell programs."*

---

## Table of Contents

- [Shell Scripts as Real Software](#shell-scripts-as-real-software)
- [The False Dichotomy](#the-false-dichotomy)
- [The Seven Laws of AstraBash Code](#the-seven-laws-of-astrabash-code)
- [Why Not Python, Ruby, or Go?](#why-not-python-ruby-or-go)
- [The Right Level of Abstraction](#the-right-level-of-abstraction)
- [On Performance](#on-performance)
- [On Compatibility](#on-compatibility)
- [On Testing Shell Code](#on-testing-shell-code)
- [Design Influences](#design-influences)
- [Anti-Patterns AstraBash Rejects](#anti-patterns-astrabash-rejects)

---

## Shell Scripts as Real Software

Shell scripts deserve the same engineering discipline as any other software. AstraBash is built on
this conviction.

The conventional wisdom says shell scripts should be "small and simple" — as soon as they get
complex, rewrite them in Python or Go. This creates a false dichotomy that leads to one of two
outcomes:

1. **The rewrite that never happens.** The "temporary" shell script accumulates 3,000 lines of
   undocumented globals, copy-pasted functions, and silent error handling. It runs production
   infrastructure. Nobody touches it.

2. **The premature rewrite.** A 200-line deployment script gets rewritten as a Python application
   with a dependency manager, a virtualenv, and three config files. Now it takes 5 minutes to set
   up on a new server and requires Python 3.9+ with specific packages installed.

AstraBash takes a third position: *complex shell programs should be well-engineered shell programs.*

---

## The False Dichotomy

Many problems belong in the shell. They are not "too complex for shell" — they are just complex
enough to benefit from engineering discipline:

| Problem Domain | Why It Belongs in Shell |
|---|---|
| **CI/CD pipelines** | Every step is already a shell command. The "script" is the pipeline. |
| **Deployment automation** | Composes `git`, `docker`, `kubectl`, `ssh`, `rsync`. Shell is the glue. |
| **System administration** | Direct access to `/proc`, `/sys`, package managers. The shell IS the interface. |
| **Build systems** | Wraps compilers, linkers, code generators. Shell knows the filesystem. |
| **Server management** | User provisioning, cron jobs, log rotation. These have no GUI. |
| **Container entry points** | Docker `ENTRYPOINT` scripts, init scripts. Always bash. |

When the problem IS the shell — when your code is fundamentally about composing system utilities —
rewriting it in Python or Go does not remove the complexity. It adds a layer of translation between
your intent and the system.

---

## The Seven Laws of AstraBash Code

### Law 1: Explicit Over Implicit

Every dependency is declared. Every import is visible. No magic sourcing, no auto-loading of
unknown functions, no implicit globals from the environment.

```bash
# Every dependency is visible at the top of the script
ab::import log str task http

# vs. the anti-pattern: sourcing unknown files from PATH
source utils.sh   # what's in here? nobody knows
```

### Law 2: Fail Fast and Loudly

Silent failures are the worst kind. AstraBash mandates `set -euo pipefail` everywhere and provides
structured error handling that tells you exactly what failed and where.

```bash
set -euo pipefail   # mandatory

# Instead of:
result=$(risky_command) || true   # silently swallows failure

# Use:
if ! result=$(risky_command); then
  ab::error::throw "risky_command failed" 1
fi
```

### Law 3: Pay Only for What You Use

Lazy loading is the default. A script that needs only `log` and `str` pays no startup cost for
`task`'s async machinery, `docker`'s container management, or any other module it does not use.

This is not just a performance optimization — it is a clarity principle. If a module is not
imported, it does not exist in your script's namespace. There is no hidden behavior.

### Law 4: Names Are Contracts

Every public function is named `ab::<module>::<verb>`. Every internal function is named
`_ab_<module>_<verb>`. Every internal variable is `_AB_<MODULE>_<name>`. There are no exceptions.

This makes it instantly clear:
- What is public API and what is an implementation detail
- Which module a function belongs to
- Whether a variable is safe to reference from outside the module

### Law 5: Idempotent by Default

Every module import is idempotent. The load guard ensures that sourcing a module twice has
exactly the same effect as sourcing it once. This is not optional — it is guaranteed by the
framework.

```bash
ab::import str
ab::import str
ab::import str   # exactly three times — same result as once
```

This property makes it safe for multiple scripts, modules, and plugins to all import the same
dependencies without coordinating with each other.

### Law 6: Leave No Trace

Modules do not modify the global environment in unexpected ways. Internal state is prefixed with
`_AB_<MODULE>_`. Public functions use `local` for all their working variables. An unimported
module leaves zero trace in the environment.

```bash
# Wrong: function pollutes global
process_files() {
  COUNT=0          # global leak
  for f in "$@"; do
    COUNT=$(( COUNT + 1 ))
  done
}

# Right: local variables only
ab::file::count() {
  local count=0
  local f
  for f in "$@"; do
    count=$(( count + 1 ))
  done
  printf '%d' "${count}"
}
```

### Law 7: Test Everything

Shell code is testable. The excuse "shell is hard to test" reflects lack of tooling, not an
inherent property of the language. AstraBash ships with a complete test infrastructure and 1517+
assertions demonstrating that every module, every edge case, and every error path can be tested.

---

## Why Not Python, Ruby, or Go?

These are excellent languages. Use them when they are the right tool.

Shell is the right tool when:

- **You are composing system utilities.** `grep`, `awk`, `sed`, `curl`, `git`, `docker`, `kubectl`
  — these are your building blocks. The shell is the language for composing them.
- **Zero-dependency distribution matters.** A shell script runs on any server with Bash 4.4+,
  which is every Linux server released after 2014. No interpreter, no virtualenv, no `go build`.
- **The interface IS the terminal.** System administration, cron jobs, init scripts — these run
  in shell environments. Wrapping them in Python adds a layer of indirection without benefit.
- **You own the filesystem.** Shell scripts have direct, idiomatic access to files, pipes,
  environment variables, and signals. Python can do this, but it requires importing `os`, `sys`,
  `subprocess`, `signal`, etc.
- **Startup time matters at scale.** Running a shell script 10,000 times in a cron job costs
  10,000 shell startups. Running a Python script costs 10,000 Python interpreter startups, which
  is ~10× slower.

Use Python, Go, or Ruby when:
- You need complex data structures (graphs, tries, matrices)
- You need robust HTTP servers, database clients, or GUI frameworks
- You need strong typing, interfaces, or generics
- The team is not proficient in shell
- You need extensive third-party libraries

---

## The Right Level of Abstraction

AstraBash adds exactly enough structure to make shell programs maintainable:

| Added | Not Added |
|---|---|
| Namespaces (via naming conventions) | Object systems or classes |
| Module system (via `ab::import`) | Type hierarchies |
| Dependency management (via manifests) | Compile steps |
| Testing infrastructure | A new language runtime |
| Structured logging | A new execution model |
| Async task engine | Threading semantics |

The shell itself does the rest. Pipes, redirections, job control, signal handling, here-documents,
process substitution — all of these work exactly as they always have. AstraBash adds a layer of
structure on top; it does not replace the foundation.

---

## On Performance

Shell is not the fastest runtime. It is also almost never the bottleneck.

The real bottlenecks in shell scripts are:
1. **Network I/O** — HTTP calls, SSH, database queries
2. **Process spawning** — each `$()` subshell, each external command
3. **Disk I/O** — reading large files, watching directories

AstraBash addresses (1) with the async task engine — parallel HTTP calls instead of sequential
ones. AstraBash addresses (2) with lazy loading (fewer startups) and output parameters (fewer
subshells). Disk I/O is unavoidable and not AstraBash's concern.

"Shell is too slow" is almost always a measurement problem, not a runtime problem. When someone
benchmarks shell vs Python for a task, they often compare an unoptimized shell script against a
well-optimized Python program. When you profile the shell script and identify the actual
bottlenecks, the gap usually narrows dramatically.

---

## On Compatibility

AstraBash supports Bash 4.4+ and Zsh 5.0+. These were released in 2016 and 2015 respectively.
Any server running a modern Linux distribution has both available.

The decision to support both shells was deliberate:
- Many macOS developers prefer Zsh (it is the default since macOS Catalina)
- Many servers run Bash (it is the default on most Linux distributions)
- Cross-shell scripts are more portable and more widely applicable

The `compat.sh` layer is the price paid for this compatibility. It is worth it: the alternative
is maintaining separate Bash and Zsh versions of the entire framework.

---

## On Testing Shell Code

The common objection — "shell is hard to test" — reflects the absence of testing culture in the
shell scripting community, not an inherent limitation.

Shell functions CAN be tested:
- They take arguments
- They produce output (stdout/stderr)
- They have exit codes
- They modify state (variables, files, processes)

All of these are testable. The AstraBash test infrastructure demonstrates this with 1517+ assertions
covering pure utility functions, stateful operations, async behavior, and error handling.

The discipline of writing testable shell code requires the same practices as any other language:
- Functions do one thing
- Side effects are explicit
- Dependencies are injected, not hardcoded
- Error paths are documented

AstraBash's module system naturally encourages all four practices.

---

## Design Influences

AstraBash's design draws from:

| Influence | What was borrowed |
|---|---|
| **Ruby's gem system** | Self-describing packages with metadata, versioning, and dependencies |
| **Node.js module system** | Explicit imports, no implicit globals, idempotent require |
| **Python's `import` system** | Cached after first load, sys.modules as the single truth |
| **Go's toolchain philosophy** | Fast reproducible builds, generated artifacts, single-binary distribution |
| **Unix philosophy** | Small tools that compose well; each module does one thing |
| **Erlang's fault tolerance** | Fail fast, recover explicitly, let it crash with useful diagnostics |
| **Java's package system** | Namespace conventions prevent name collisions in large codebases |
| **Rust's error handling** | Errors are values; propagation is explicit; no silent failures |

---

## Anti-Patterns AstraBash Rejects

| Anti-Pattern | Why It's Rejected | AstraBash Alternative |
|---|---|---|
| Global function soup | Functions from unknown files pollute global namespace | `ab::<module>::` namespacing |
| `source utils.sh` | Hidden dependencies; unknown what's loaded | `ab::import` with manifest deps |
| `set +e` to suppress errors | Errors become invisible | `ab::error::suppress` for intentional suppression |
| `echo "1"` as return value | Forces `$()` subshell; costs 50ms on cloud | Output parameters (`_AB_TASK_LAST_ID`) |
| Copy-paste utility functions | Divergence across repos; bugs fixed in one, not others | Single source of truth via `ab::import` |
| `$(date +'%s')` in a loop | 1000 subshells = 50 seconds on cloud | `ab::compat::hrtime_ms` — zero subshells |
| Undocumented dependencies | `command -v jq` scattered throughout | `ab::capability::require jq` |
| Hardcoded paths | Scripts break when moved | `AB_ROOT_DIR` auto-detection |
| No error messages | Silent failures; unknown exit codes | `ab::error::throw "message" CODE` |
