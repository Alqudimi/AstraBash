#!/usr/bin/env bash
# =============================================================================
# Test Suite: build determinism (byte-reproducible generated/ artifacts)
#
# Root-cause regression: `ab build` used to iterate manifests in find(1)
# order (filesystem-dependent, non-deterministic) and stamped every artifact
# with a volatile `# Generated: <UTC timestamp>` header. Two builds of
# identical sources therefore produced different bytes, dirtying generated/
# on every run and making CI diffs noisy.
#
# Fix (bin/ab): manifest/file iteration is now `LC_ALL=C sort -z`ed and the
# headers carry the stable tool version (`# Generator: ab vX.Y.Z`).
#
# This suite is HERMETIC: it copies bin/ runtime/ modules/ into a mktemp
# scratch root, runs `ab build` and `ab bundle` twice THERE, and compares
# bytes — the repository's real generated/ and dist/ are never touched, so
# the suite is safe under `tests/runner.sh --parallel`.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AB_ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

TESTS_PASSED=0
TESTS_FAILED=0

_t_ok() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033✔\033 %s\n' "$1"
}
_t_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033✖\033 %s\n  expected=%s got=%s\n' "$1" "${2:-?}" "${3:-?}"
}
_t_eq() { [[ "$2" == "$3" ]] && _t_ok "$1" || _t_fail "$1" "$2" "$3"; }
_t_hdr() { printf '\n\033── %s ──\033\n' "$1"; }

SCRATCH="$(mktemp -d)"
cleanup() { rm -rf "${SCRATCH}"; }
trap cleanup EXIT

# Hermetic copy: only what bin/ab build/bundle actually reads.
mkdir -p "${SCRATCH}/run1" "${SCRATCH}/run2"
cp -r "${AB_ROOT_DIR}/bin" "${AB_ROOT_DIR}/runtime" "${AB_ROOT_DIR}/modules" "${SCRATCH}/"

# ---------------------------------------------------------------------------
_t_hdr "Two consecutive builds produce byte-identical artifacts"

for run in run1 run2; do
  if ! bash "${SCRATCH}/bin/ab" build >"${SCRATCH}/${run}.log" 2>&1; then
    _t_fail "ab build (in scratch, ${run})" "exit 0" "non-zero"
    sed -n '1,20p' "${SCRATCH}/${run}.log" >&2
    printf '\n\033── Results ──\033\n'
    printf '  \033Passed:  %d\033\n' "${TESTS_PASSED}"
    printf '  \033Failed:  %d\033\n' "${TESTS_FAILED}"
    exit 1
  fi
  mkdir -p "${SCRATCH}/${run}/gen"
  cp "${SCRATCH}/generated/autoload.map" "${SCRATCH}/generated/index.sh" \
    "${SCRATCH}/generated/manifests.cache" "${SCRATCH}/${run}/gen/"
done

for artifact in autoload.map index.sh manifests.cache; do
  if cmp -s "${SCRATCH}/run1/gen/${artifact}" "${SCRATCH}/run2/gen/${artifact}"; then
    _t_ok "build #1 == build #2: ${artifact} (byte-identical)"
  else
    _t_fail "build #1 == build #2: ${artifact} (byte-identical)" "identical" "differs"
    diff "${SCRATCH}/run1/gen/${artifact}" "${SCRATCH}/run2/gen/${artifact}" | head -10 >&2 || true
  fi
done

# ---------------------------------------------------------------------------
_t_hdr "Headers are stable (no volatile timestamps)"

# Any line matching '# Generated:' re-appears with a new wall-clock value on
# every build and is banned from generated artifacts since the fix.
_stamped=0
for artifact in autoload.map index.sh manifests.cache; do
  # grep -c prints "0" AND exits 1 on no-match; || true keeps the printed
  # count without aborting under set -e (an extra "|| printf 0" would
  # concatenate a second zero and break the arithmetic below).
  n="$(grep -c '^# Generated:' "${SCRATCH}/run2/gen/${artifact}" 2>/dev/null || true)"
  n="${n:-0}"
  _stamped=$((_stamped + n))
done
_t_eq "artifacts with volatile '# Generated:' header" "0" "${_stamped}"

# The stable header must name the generator tool version instead.
if grep -q '^# Generator: ab v' "${SCRATCH}/run2/gen/autoload.map" \
  && grep -q '^# Generator: ab v' "${SCRATCH}/run2/gen/manifests.cache" \
  && grep -q '^# Generator: ab v' "${SCRATCH}/run2/gen/index.sh"; then
  _t_ok "stable '# Generator: ab vX.Y.Z' header present in all three artifacts"
else
  _t_fail "stable '# Generator: ab vX.Y.Z' header present in all three artifacts" "present" "missing"
fi

# ---------------------------------------------------------------------------
_t_hdr "index.sh module inventory is deterministically ordered"

# Inventory lines ('# - <module>  <relpath>') must already be sorted; the
# generator iterates manifests in LC_ALL=C byte order.
if diff <(sed -n 's/^# - //p' "${SCRATCH}/run2/gen/index.sh") \
        <(sed -n 's/^# - //p' "${SCRATCH}/run2/gen/index.sh" | LC_ALL=C sort) >/dev/null; then
  _t_ok "index.sh inventory lines are sorted (LC_ALL=C)"
else
  _t_fail "index.sh inventory lines are sorted (LC_ALL=C)" "sorted" "unsorted"
fi

# ---------------------------------------------------------------------------
_t_hdr "Two consecutive bundles are byte-identical"

for run in run1 run2; do
  if ! bash "${SCRATCH}/bin/ab" bundle --output "${SCRATCH}/${run}/bundle.sh" \
    >"${SCRATCH}/${run}.bundle.log" 2>&1; then
    _t_fail "ab bundle (in scratch, ${run})" "exit 0" "non-zero"
    sed -n '1,20p' "${SCRATCH}/${run}.bundle.log" >&2
  fi
done
if cmp -s "${SCRATCH}/run1/bundle.sh" "${SCRATCH}/run2/bundle.sh"; then
  _t_ok "bundle #1 == bundle #2 (byte-identical)"
else
  _t_fail "bundle #1 == bundle #2 (byte-identical)" "identical" "differs"
fi
if [[ -s "${SCRATCH}/run2/bundle.sh" ]]; then
  _t_ok "bundle is non-empty"
else
  _t_fail "bundle is non-empty" "non-empty" "missing or empty"
fi

# ---------------------------------------------------------------------------
printf '\n\033── Results ──\033\n'
printf '  \033Passed:  %d\033\n' "${TESTS_PASSED}"
printf '  \033Failed:  %d\033\n' "${TESTS_FAILED}"
printf '\n'
[[ "${TESTS_FAILED}" -eq 0 ]] || exit 1
