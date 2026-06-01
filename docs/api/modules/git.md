# git — Git Operations

The `git` module provides a high-level interface to common Git operations, with error handling, branch management, and repository inspection utilities.

```bash
ab::import git
```

**Requires:** `git` in `$PATH`.

---

## Repository State

### `ab::git::is_repo [PATH]`

Exit 0 if the path (default: current directory) is inside a Git repository.

```bash
ab::git::is_repo || ab::log::fatal "Not a git repository"
ab::git::is_repo /path/to/project && echo "Git repo found"
```

### `ab::git::root [PATH]`

Print the root directory of the current git repository.

```bash
ROOT="$(ab::git::root)"
cd "${ROOT}"
```

### `ab::git::is_clean [PATH]`

Exit 0 if the working tree has no uncommitted changes.

```bash
ab::git::is_clean || ab::log::fatal "Uncommitted changes — please commit or stash"
```

### `ab::git::is_dirty [PATH]`

Exit 0 if there are uncommitted changes.

```bash
if ab::git::is_dirty; then
  ab::log::warn "Working tree has uncommitted changes"
fi
```

---

## Branch Operations

### `ab::git::branch [PATH]`

Print the current branch name.

```bash
BRANCH="$(ab::git::branch)"
ab::log::info "On branch: ${BRANCH}"
```

### `ab::git::branches [PATH]`

List all local branches (one per line).

```bash
while IFS= read -r branch; do
  ab::log::info "Branch: ${branch}"
done < <(ab::git::branches)
```

### `ab::git::remote_branches [REMOTE] [PATH]`

List remote branches.

```bash
ab::git::remote_branches origin
```

### `ab::git::is_branch NAME [PATH]`

Exit 0 if the named branch exists.

```bash
ab::git::is_branch "release/v2.0" && echo "Release branch exists"
```

### `ab::git::checkout BRANCH [--create] [PATH]`

Checkout a branch. Use `--create` to create it.

```bash
ab::git::checkout main
ab::git::checkout feature/my-feature --create
```

### `ab::git::merge BRANCH [PATH]`

Merge a branch into the current branch.

```bash
ab::git::merge develop
```

---

## Commit Operations

### `ab::git::commit MESSAGE [PATH]`

Stage all changes and commit.

```bash
ab::git::commit "feat: add retry module"
```

### `ab::git::add [FILES...] [PATH]`

Stage files. Default: stage all changes.

```bash
ab::git::add
ab::git::add modules/str/str.sh modules/str/manifest.sh
```

### `ab::git::last_commit [FORMAT] [PATH]`

Print information about the last commit.

Format: `hash` (short hash), `full_hash`, `message`, `author`, `date`, `all`.

```bash
HASH="$(ab::git::last_commit hash)"
MSG="$(ab::git::last_commit message)"
DATE="$(ab::git::last_commit date)"
```

### `ab::git::log [N] [PATH]`

Print last N commits (default: 10) as formatted log.

```bash
ab::git::log 5
```

### `ab::git::count_commits [SINCE] [PATH]`

Print the total number of commits.

```bash
TOTAL="$(ab::git::count_commits)"
SINCE_TAG="$(ab::git::count_commits "v2.0.0")"
```

---

## Tag Operations

### `ab::git::tag NAME [MESSAGE] [PATH]`

Create a tag.

```bash
ab::git::tag "v2.3.0"
ab::git::tag "v2.3.0" "Release v2.3.0"   # annotated tag
```

### `ab::git::tags [PATH]`

List all tags (one per line, newest first).

```bash
LATEST_TAG="$(ab::git::tags | head -1)"
```

### `ab::git::last_tag [PATH]`

Print the most recent tag.

```bash
VERSION="$(ab::git::last_tag)"
```

### `ab::git::is_tag NAME [PATH]`

Exit 0 if the tag exists.

---

## Remote Operations

### `ab::git::remote_url [REMOTE] [PATH]`

Print remote URL.

```bash
URL="$(ab::git::remote_url origin)"
```

### `ab::git::push [REMOTE] [BRANCH] [--tags] [PATH]`

Push to remote.

```bash
ab::git::push
ab::git::push origin main
ab::git::push origin --tags
```

### `ab::git::pull [REMOTE] [BRANCH] [PATH]`

Pull from remote.

```bash
ab::git::pull
ab::git::pull origin main
```

### `ab::git::fetch [REMOTE] [PATH]`

Fetch from remote without merging.

```bash
ab::git::fetch origin
```

### `ab::git::clone URL [DEST] [--depth N]`

Clone a repository.

```bash
ab::git::clone https://github.com/Alqudimi/AstraBash.git
ab::git::clone https://github.com/Alqudimi/AstraBash.git /opt/astrabash --depth 1
```

---

## Status & Diff

### `ab::git::status [PATH]`

Print the short status (like `git status --short`).

```bash
ab::git::status
```

### `ab::git::diff [FILES...] [PATH]`

Print uncommitted changes.

```bash
ab::git::diff
ab::git::diff modules/str/str.sh
```

### `ab::git::diff_staged [PATH]`

Print staged (indexed) changes.

### `ab::git::changed_files [PATH]`

List files with uncommitted changes.

```bash
while IFS= read -r file; do
  ab::log::warn "Modified: ${file}"
done < <(ab::git::changed_files)
```

---

## Configuration

### `ab::git::config_get KEY [SCOPE]`

Read a git config value. Scope: `local` (default), `global`, `system`.

```bash
EMAIL="$(ab::git::config_get "user.email")"
NAME="$(ab::git::config_get "user.name")"
```

### `ab::git::config_set KEY VALUE [SCOPE]`

Set a git config value.

```bash
ab::git::config_set "user.email" "dev@example.com" local
```

---

## Stash

### `ab::git::stash [MESSAGE]`

Stash uncommitted changes.

```bash
ab::git::stash "WIP: feature branch"
```

### `ab::git::stash_pop`

Apply and remove the latest stash.

```bash
ab::git::stash_pop
```

---

## Production Example: Auto-Version from Git Tags

```bash
#!/usr/bin/env bash
set -euo pipefail
source astrabash.sh
ab::import git log semver

ab::git::is_repo || ab::log::fatal "Must run from within a git repository"
ab::git::is_clean || ab::log::warn "Working tree has uncommitted changes"

LAST_TAG="$(ab::git::last_tag)"
BRANCH="$(ab::git::branch)"
COMMITS_SINCE="$(ab::git::count_commits "${LAST_TAG}")"

ab::log::info "Last tag: ${LAST_TAG}"
ab::log::info "Branch: ${BRANCH}"
ab::log::info "Commits since tag: ${COMMITS_SINCE}"

if [[ "${COMMITS_SINCE}" == "0" ]]; then
  ab::log::info "No new commits — skipping version bump"
  exit 0
fi

NEW_VERSION="$(ab::semver::bump_patch "${LAST_TAG#v}")"
ab::log::info "Bumping to: v${NEW_VERSION}"

ab::git::tag "v${NEW_VERSION}" "Release v${NEW_VERSION}"
ab::git::push origin --tags

ab::log::success "Tagged and pushed v${NEW_VERSION}"
```

---

## See Also

- [semver module](semver.md) — semantic version parsing and comparison
- [http module](../index.md#http) — GitHub API calls
- [Cookbook: Git Automation](../../docs/examples/system-administration.md)
