---
name: dual-release
description: >-
  Port changes between release/v4 (v4) and develop/main (v5), prepare
  CHANGELOG.md for release, open/merge the GitFlow develop-to-main PR, and
  publish paired v4 and v5 GitHub releases for GEOS-ESM/ESMA_cmake. Use when
  the user asks to port a PR across v4/v5 or cut new ESMA_cmake releases.
---

# ESMA_cmake Dual v4 / v5 Release Workflow

Follow this procedure when porting changes between `release/v4` and `develop` and publishing paired `v4.x.y` and `v5.x.y` releases.

Always run `gh` and `git` commands with `export GH_PAGER=cat PAGER=cat`.

## 1. Inspect Current State (Read-Only)

1. Run `git fetch --tags --prune origin` (or inspect remote refs with `git ls-remote origin`).
2. Inspect the source PR(s) with `gh pr view <num> --json title,baseRefName,headRefName,body,labels,files,mergedAt`.
3. Check the latest releases (`gh release list -L 6`) and the top of `CHANGELOG.md` on both `origin/release/v4` and `origin/develop`.
4. Check diffs of the changed non-changelog files between `origin/release/v4` and `origin/develop`. Do **not** blindly copy `external_libraries/` or CI files across branches — those intentionally diverge for FMS 2024 vs. FMS 2026.

## 2. Confirm Decisions Before Mutating GitHub

Before creating branches, PRs, or releases, confirm with the user if not already specified:

1. **Version numbers** (e.g., `v4.58.0` & `v5.30.0` vs. patch `v4.57.2` & `v5.29.2`):
   - Repo convention: `### Added` or `### Changed` entries (and standalone fixes) usually get a **minor** bump; quick follow-up fixes to a just-released feature get a **patch** bump.
2. **Execution scope**:
   - Open the prep/port PRs and pause for review, **or**
   - Wait for CI checks before merging, **or**
   - Run end-to-end with `--admin` merge and publish both GitHub releases.

## 3. Execute the PR Sequence

Always use **merge commits** (`--merge`), never squash/rebase, and always attach a required diff label (usually `0 diff`). Use today's date (`YYYY-MM-DD`) in `CHANGELOG.md` headers.

### A. Prepare the source branch's `CHANGELOG.md` (only if needed)

If the already-merged PR only added bullets under `## [Unreleased]` (no version heading yet):

1. Create a short-lived branch from `origin/release/v4` (or `origin/develop`), e.g. `chore/v4-prepare-<version>`.
2. Move the `[Unreleased]` entries into `## [<version>] - YYYY-MM-DD` directly above the previous release, keeping `## [Unreleased]` with its six empty subsections (`Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`).
3. Commit (`Target v<version> in CHANGELOG.md`), push, open a PR with label `0 diff` (e.g. `v4: Prepare CHANGELOG for v<version> release`), and merge with `--merge --delete-branch` (plus `--admin` if approved).

### B. Port to the sibling branch (`release/v4` ↔ `develop`)

1. Branch from `origin/develop` (e.g. `feature/v5-<short-name>`) or `origin/release/v4` (e.g. `feature/v4-<short-name>`).
2. Port the code changes:
   - If the touched file(s) had no other divergence between branches, `git checkout origin/<source> -- <file>` is exact; otherwise cherry-pick/apply carefully and verify the diff.
3. Add the matching `## [<version>] - YYYY-MM-DD` entry directly above the previous release in `CHANGELOG.md` (leaving `## [Unreleased]` empty).
4. Commit, push, and open a PR referencing the source PR (`Port of #<src> to develop (v5).`) and targeting `v<version>` in `CHANGELOG.md`, with label `0 diff` (plus `bugfix`/`enhancement` if appropriate).
5. Merge with `--merge --delete-branch` (plus `--admin` if approved).

### C. GitFlow PR: `develop` → `main`

1. Open a PR from `develop` into `main`:
   - Title: `GitFlow: Merge develop into main`
   - Label: `0 diff`
   - Body: brief note for the `v5.*` release (include `Closes #<issue>` if a linked issue is still open).
2. Merge with `gh pr merge <num> --merge` (plus `--admin` if approved).
   - **CRITICAL**: **Never** pass `--delete-branch` on the `develop` → `main` PR.

> Note: Immediately after `gh pr create` or a prior merge, GitHub may take a few seconds to compute mergeability; if `gh pr merge` fails transiently, wait 3–5 seconds and retry once.

## 4. Publish the Paired GitHub Releases

Always publish `v4` with `--latest=false` and `v5` with `--latest` so `v5` remains marked **Latest**.

1. **v4 release** (`--target release/v4 --latest=false`):
   - Tag: `v4.X.Y`
   - Title: `v4: <concise summary>`
2. **v5 release** (`--target main --latest`):
   - Tag: `v5.X.Y`
   - Title: `v5: <concise summary>`

Use this release-notes template for each:

```markdown
<1-2 sentence summary of the release.>

---

## From `CHANGELOG.md`

### <Added|Changed|Fixed>

- <exact changelog bullet(s)>

## What's Changed
* <PR title> by @<author> in https://github.com/GEOS-ESM/ESMA_cmake/pull/<num>


**Full Changelog**: https://github.com/GEOS-ESM/ESMA_cmake/compare/<prev_tag>...<new_tag>
```

## 5. Sync Local Repo and Verify

1. Sync local branches and tags:
   ```sh
   git fetch --tags --prune origin
   git checkout main && git merge --ff-only origin/main
   git checkout develop && git merge --ff-only origin/develop
   git checkout release/v4 && git merge --ff-only origin/release/v4
   git checkout main
   ```
2. Verify:
   - `gh release list -L 5` shows `v5.X.Y` as `Latest` and `v4.X.Y` without `Latest`.
   - `git rev-parse v4.X.Y` matches `origin/release/v4`, and `git rev-parse v5.X.Y` matches `origin/main`.
   - `git diff origin/release/v4 origin/main -- <ported-files>` is empty (for files expected to match).
   - `CHANGELOG.md` on both `origin/release/v4` and `origin/main` has the new dated section and a clean `[Unreleased]` section.
   - `git status` is clean on `main` and no temporary branches remain.
