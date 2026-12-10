# Dependency Resolution

The dependency resolver (`runtime/resolver.sh`) ensures modules are sourced in the correct order by computing a topological sort of the dependency graph.

---

## The Problem

If `task` depends on `log` and `str`, and you import `task`, the resolver must ensure:
1. `log` is sourced before `task`
2. `str` is sourced before `task`
3. If `str` itself depends on something, that must come before `str`

The naive approach (source dependencies when you see them) fails for diamond dependencies:

```
       task
      /    \
   log      str
      \    /
       core
```

Without topological sort, `core` might be sourced twice.

---

## Kahn's Algorithm

AstraBash's resolver uses Kahn's algorithm:

```
Input:  dependency graph (adjacency list)
Output: topologically sorted order

1. Build in-degree count for each node
2. Add all nodes with in-degree 0 to a queue
3. While queue is not empty:
   a. Remove a node N from queue
   b. Add N to output
   c. For each dependency M that N satisfies:
      - Decrement M's in-degree
      - If M's in-degree reaches 0, add to queue
4. If output doesn't contain all nodes → circular dependency detected
```

---

## Circular Dependency Detection

```bash
# Circular dependency causes a fatal error
ab::import moduleA   # depends on moduleB
# moduleB depends on moduleA → circular!

# Error message:
# ab::resolver: circular dependency detected: moduleA → moduleB → moduleA
```

When designing modules, always ensure the dependency graph is a DAG (directed acyclic graph).

### Breaking Circular Dependencies

If two modules seem to need each other:

1. **Extract the common part** into a third module that both depend on
2. **Use optional deps** (`AB_MODULE_OPTIONAL_DEPS`) — these are not auto-imported
3. **Restructure** — reconsider whether both directions are truly needed

---

## API

```bash
# Resolve load order for one module (one id per line, dependencies first)
ab::resolver::resolve "http"
# → json
#   http

# Resolve load order for a list of modules (alias: resolve_dep_order)
ab::resolver::resolve_list "task log str"
ab::resolver::resolve_dep_order "task log str"   # same result

# Check the whole registry for circular dependencies (exit 0 = clean)
ab::resolver::check_cycles

# Exit 0 if a cycle EXISTS (inverse of check_cycles;
# accepts optional module list to limit the check)
ab::resolver::has_cycle "moduleA moduleB"

# Get direct dependencies (required + optional) of a module
ab::resolver::get_deps "task"

# Show every module that depends on MODULE_ID
ab::resolver::reverse_deps "str"

# Print an indented dependency tree
ab::resolver::print_tree "http"
# → http
#     ├─ json
#         └─ (no dependencies)

# Drop memoized resolution results
ab::resolver::invalidate_cache
```

Resolution is deterministic (dependencies are visited in manifest declaration
order) and memoized per root, so repeated `resolve` calls return identical
output. Optional dependencies resolve only when they are registered — a
missing optional dependency is skipped instead of failing the import.

---

## Dependency Declaration

In `manifest.sh`:

```bash
AB_MODULE_DEPS=("log" "str")            # always auto-imported
AB_MODULE_OPTIONAL_DEPS=("json")        # checked, not auto-imported
```

### Required vs Optional

```bash
# Required (AB_MODULE_DEPS):
# - Automatically imported before this module
# - Fatal error if not found
AB_MODULE_DEPS=("log" "str")

# Optional (AB_MODULE_OPTIONAL_DEPS):
# - Module checks if it's loaded and uses it if available
# - Not fatal if missing
AB_MODULE_OPTIONAL_DEPS=("json")

# In module code — check before using optional dep:
if ab::loaded "json"; then
  data="$(ab::json::get "${input}" ".field")"
else
  # fallback implementation
  data="$(printf '%s' "${input}" | grep -o '"field":"[^"]*"' | cut -d'"' -f4)"
fi
```

---

## Dependency Graph Visualization

```bash
# Print the full dependency graph
ab graph

# Print one module's dependency tree
ab graph task
# task
#   └─ log
#   └─ str

# Print reverse dependencies (what depends on log)
ab graph --reverse log
# log
#   └─ task (depends on log)
#   └─ http (depends on log)
#   └─ store (depends on log)
```

---

## Best Practices

### Keep Dependency Trees Shallow

```bash
# GOOD: flat dependencies
AB_MODULE_DEPS=("log")

# ACCEPTABLE: two levels
AB_MODULE_DEPS=("log" "str")

# COMPLEX: avoid if possible (increases boot time)
AB_MODULE_DEPS=("log" "str" "math" "arr" "format" "template" "store")
```

Deep dependency chains slow boot and make the graph harder to reason about.

### Use the Core Modules Freely

`log`, `str`, and `math` are designed to be depended upon freely:
- They have no dependencies themselves
- They load quickly (~2ms each)
- Every significant module depends on at least `log`

### Avoid Depending on Heavy Modules

Think carefully before adding these to `AB_MODULE_DEPS`:
- `task` — loads worker infrastructure (~45ms import)
- `http` — requires curl/wget check at import
- `docker` — checks docker daemon connectivity

Use `AB_MODULE_OPTIONAL_DEPS` for these unless they are truly always required.
