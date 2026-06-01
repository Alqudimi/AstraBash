# semver — Semantic Versioning

The `semver` module provides semantic version parsing, comparison, validation, and manipulation following the [SemVer 2.0.0](https://semver.org/) specification.

```bash
ab::import semver
```

---

## Parsing & Validation

### `ab::semver::valid VERSION`

Exit 0 if the string is a valid semver (with or without `v` prefix).

```bash
ab::semver::valid "2.3.0"      # → exit 0
ab::semver::valid "v2.3.0"     # → exit 0 (v prefix allowed)
ab::semver::valid "2.3.0-rc.1" # → exit 0 (prerelease)
ab::semver::valid "2.3"        # → exit 1 (missing patch)
ab::semver::valid "not-a-ver"  # → exit 1
```

### `ab::semver::parse VERSION`

Print the components as `MAJOR MINOR PATCH [PRERELEASE] [BUILD]` (space-separated).

```bash
ab::semver::parse "2.3.0-rc.1+build.456"
# → 2 3 0 rc.1 build.456
```

### `ab::semver::major VERSION`

```bash
ab::semver::major "2.3.0"   # → 2
```

### `ab::semver::minor VERSION`

```bash
ab::semver::minor "2.3.0"   # → 3
```

### `ab::semver::patch VERSION`

```bash
ab::semver::patch "2.3.0"   # → 0
```

### `ab::semver::prerelease VERSION`

```bash
ab::semver::prerelease "2.3.0-rc.1"   # → rc.1
ab::semver::prerelease "2.3.0"        # → (empty)
```

### `ab::semver::build VERSION`

```bash
ab::semver::build "2.3.0+build.456"   # → build.456
```

### `ab::semver::strip VERSION`

Remove `v` prefix and build metadata.

```bash
ab::semver::strip "v2.3.0+build.456"   # → 2.3.0
```

---

## Comparison

### `ab::semver::compare A B`

Compare two versions. Prints: `-1` (A < B), `0` (A == B), `1` (A > B).

```bash
ab::semver::compare "1.0.0" "2.0.0"   # → -1
ab::semver::compare "2.0.0" "2.0.0"   # → 0
ab::semver::compare "3.0.0" "2.0.0"   # → 1
```

### `ab::semver::eq A B`

Exit 0 if A == B.

```bash
ab::semver::eq "2.3.0" "2.3.0" && echo "same version"
```

### `ab::semver::gt A B`

Exit 0 if A > B.

```bash
ab::semver::gt "2.3.0" "2.2.0" && echo "newer version"
```

### `ab::semver::lt A B`

Exit 0 if A < B.

```bash
ab::semver::lt "1.0.0" "2.0.0" && echo "older version"
```

### `ab::semver::ge A B`

Exit 0 if A >= B.

### `ab::semver::le A B`

Exit 0 if A <= B.

---

## Version Bumping

### `ab::semver::bump_major VERSION`

Increment MAJOR, reset MINOR and PATCH to 0.

```bash
ab::semver::bump_major "1.2.3"   # → 2.0.0
```

### `ab::semver::bump_minor VERSION`

Increment MINOR, reset PATCH to 0.

```bash
ab::semver::bump_minor "1.2.3"   # → 1.3.0
```

### `ab::semver::bump_patch VERSION`

Increment PATCH.

```bash
ab::semver::bump_patch "1.2.3"   # → 1.2.4
```

### `ab::semver::set_prerelease VERSION PRERELEASE`

Set the prerelease identifier.

```bash
ab::semver::set_prerelease "1.2.3" "rc.1"   # → 1.2.3-rc.1
ab::semver::set_prerelease "1.2.3-rc.1" ""  # → 1.2.3  (remove prerelease)
```

### `ab::semver::set_build VERSION BUILD`

Set the build metadata.

```bash
ab::semver::set_build "1.2.3" "20240101"   # → 1.2.3+20240101
```

---

## Range Matching

### `ab::semver::satisfies VERSION RANGE`

Exit 0 if VERSION satisfies the range expression.

Supported range operators: `>`, `>=`, `<`, `<=`, `=`, `~` (patch-compatible), `^` (minor-compatible).

```bash
ab::semver::satisfies "2.3.0" ">=2.0.0"    # → exit 0
ab::semver::satisfies "1.5.0" "^1.0.0"     # → exit 0 (1.x.x)
ab::semver::satisfies "2.3.0" "~2.3.0"     # → exit 0 (2.3.x)
ab::semver::satisfies "3.0.0" "^2.0.0"     # → exit 1 (breaking change)
ab::semver::satisfies "2.3.0" ">=2.0.0 <3.0.0"  # → exit 0 (AND range)
```

### `ab::semver::max_satisfying VERSIONS RANGE`

Print the highest version that satisfies the range.

```bash
VERSIONS="1.0.0 1.5.0 2.0.0 2.3.0 3.0.0"
ab::semver::max_satisfying "${VERSIONS}" "^2.0.0"   # → 2.3.0
```

---

## Sorting

### `ab::semver::sort VERSIONS...`

Print versions sorted from lowest to highest.

```bash
ab::semver::sort "3.0.0" "1.0.0" "2.5.0" "2.0.0"
# → 1.0.0
#   2.0.0
#   2.5.0
#   3.0.0
```

### `ab::semver::sort_desc VERSIONS...`

Sort from highest to lowest.

```bash
LATEST="$(ab::semver::sort_desc "${VERSIONS[@]}" | head -1)"
```

---

## Production Example: Automated Release Versioning

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import semver git log

CURRENT="$(ab::git::last_tag)"
CURRENT="${CURRENT#v}"

ab::semver::valid "${CURRENT}" || ab::log::fatal "Invalid current version: ${CURRENT}"

ab::log::info "Current version: ${CURRENT}"

# Determine bump type from commit messages since last tag
COMMITS="$(ab::git::log 50)"
if ab::str::contains "${COMMITS}" "BREAKING CHANGE"; then
  NEW="$(ab::semver::bump_major "${CURRENT}")"
  TYPE="major"
elif ab::str::contains "${COMMITS}" "feat:"; then
  NEW="$(ab::semver::bump_minor "${CURRENT}")"
  TYPE="minor"
else
  NEW="$(ab::semver::bump_patch "${CURRENT}")"
  TYPE="patch"
fi

ab::semver::gt "${NEW}" "${CURRENT}" || ab::log::fatal "New version must be greater"

ab::log::success "Bumping ${TYPE}: ${CURRENT} → ${NEW}"

# Update version in astrabash.sh
sed -i "s/AB_VERSION=\"${CURRENT}\"/AB_VERSION=\"${NEW}\"/" astrabash.sh
ab::git::commit "chore: bump version to ${NEW}"
ab::git::tag "v${NEW}" "Release v${NEW}"
```

---

## See Also

- [git module](git.md) — git tag operations for version management
- [store module](../index.md#store) — caching version queries
